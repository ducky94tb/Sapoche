package app.sapoche.core.tv

import app.sapoche.core.InnertubeTransport
import app.sapoche.core.OkHttpDownloader
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.IOException

/**
 * Asks YouTube as its own TV app does, for a person who is not signed in, and hands the answers to [TvParser].
 * It is not a documented API and can change, so callers treat a failure as "nothing to show".
 */
class TvClient(
    private val region: () -> String = { "US" },
    private val language: () -> String = { "en" },
    private val transport: InnertubeTransport = OkHttpTvTransport(),
) {
    suspend fun home(): TvPage =
        TvParser.page(ask(TvEndpoint.BROWSE.path) { put("browseId", "default") }).from(TvEndpoint.BROWSE)

    suspend fun search(query: String): TvPage =
        TvParser.page(ask(TvEndpoint.SEARCH.path) { put("query", query) }).from(TvEndpoint.SEARCH)

    /**
     * The next cards of a row: the token goes back to [endpoint], the one whose answer it came in (see [TvShelf.moreFrom]),
     * and so do the tokens of what it answers.
     */
    suspend fun more(token: String, endpoint: TvEndpoint): List<TvShelf> =
        TvParser.more(ask(endpoint.path) { put("continuation", token) }).from(endpoint)

    suspend fun channel(id: String): TvChannel {
        val channel = TvParser.channel(id, ask(TvEndpoint.BROWSE.path) { put("browseId", id) })
        return channel.copy(shelves = channel.shelves.from(TvEndpoint.BROWSE))
    }

    suspend fun watch(videoId: String): TvWatch = TvParser.watch(videoId, ask("next") { put("videoId", videoId) })

    private fun List<TvShelf>.from(endpoint: TvEndpoint) = map { it.copy(moreFrom = endpoint) }

    private fun TvPage.from(endpoint: TvEndpoint) = copy(shelves = shelves.from(endpoint))

    private suspend fun ask(endpoint: String, fields: JsonObjectBuilder.() -> Unit): JsonElement {
        val body = buildJsonObject {
            put(
                "context",
                buildJsonObject {
                    put(
                        "client",
                        buildJsonObject {
                            put("clientName", CLIENT_NAME)
                            put("clientVersion", CLIENT_VERSION)
                            put("hl", language().ifBlank { "en" })
                            put("gl", region().ifBlank { "US" })
                        },
                    )
                },
            )
            fields()
        }
        val headers = mapOf(
            "X-YouTube-Client-Name" to CLIENT_ID.toString(),
            "X-YouTube-Client-Version" to CLIENT_VERSION,
        )
        return Json.parseToJsonElement(transport.post(endpoint, headers, body.toString()))
    }

    companion object {
        const val CLIENT_NAME = "TVHTML5"
        const val CLIENT_ID = 7

        /** The version of the TV app the answers are shaped for; held here alone. */
        const val CLIENT_VERSION = "7.20251119.10.00"
    }
}

class OkHttpTvTransport(private val client: OkHttpClient = OkHttpDownloader.defaultClient()) : InnertubeTransport {
    override suspend fun post(endpoint: String, headers: Map<String, String>, body: String): String = withContext(Dispatchers.IO) {
        val request = Request.Builder()
            .url("https://www.youtube.com/youtubei/v1/$endpoint?prettyPrint=false")
            .header("User-Agent", USER_AGENT)
            .apply { headers.forEach { (name, value) -> header(name, value) } }
            .post(body.toRequestBody("application/json".toMediaType()))
            .build()
        client.newCall(request).execute().use { response ->
            if (!response.isSuccessful) throw IOException("YouTube answered ${response.code}")
            response.body.string()
        }
    }

    companion object {
        const val USER_AGENT =
            "Mozilla/5.0 (ChromiumStylePlatform) Cobalt/25.lts.30.1034943-gold (unlike Gecko), Unknown_TV_Unknown_0/Unknown (Unknown, Unknown)"
    }
}
