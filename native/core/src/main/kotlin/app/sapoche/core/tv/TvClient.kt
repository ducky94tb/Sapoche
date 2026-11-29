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
 * Asks YouTube as its own TV app does, for the signed-in person when there is one (a [TvSession]), else signed out, and hands the answers to [TvParser].
 * It is not a documented API and can change, so callers treat a failure as "nothing to show".
 */
class TvClient(
    private val region: () -> String = { "US" },
    private val language: () -> String = { "en" },
    private val transport: InnertubeTransport = OkHttpTvTransport(),
    private val session: TvSession? = null,
) {
    suspend fun home(): TvPage = page("default")

    /** Any browse page by its id, so a card that opens a page ([TvKind.PAGE]) needs no method of its own. */
    suspend fun page(browseId: String): TvPage {
        val answer = ask(TvEndpoint.BROWSE.path, accountOnly = isAccountPage(browseId)) { put("browseId", browseId) }
            ?: return TvPage(emptyList())
        return TvParser.page(answer).from(TvEndpoint.BROWSE)
    }

    suspend fun subscriptions(): TvPage = page("FEsubscriptions")

    suspend fun history(): TvPage = page("FEhistory")

    suspend fun library(): TvPage = page("FElibrary")

    suspend fun watchLater(): TvPage = page("VLWL")

    suspend fun liked(): TvPage = page("VLLL")

    suspend fun playlist(id: String): TvPlaylist {
        val answer = ask(TvEndpoint.BROWSE.path, accountOnly = isAccountPage("VL$id")) { put("browseId", "VL$id") }
            ?: return TvPlaylist(id, "", emptyList(), null)
        return TvParser.playlist(id, answer)
    }

    /** Pages that exist only for a signed-in person: signed out they answer empty and YouTube is not asked. */
    private fun isAccountPage(browseId: String) = browseId.startsWith("FE") || browseId == "VLWL" || browseId == "VLLL"

    suspend fun search(query: String): TvPage =
        TvParser.page(ask(TvEndpoint.SEARCH.path) { put("query", query) }!!).from(TvEndpoint.SEARCH)

    /**
     * The next cards of a row: the token goes back to [endpoint], the one whose answer it came in (see [TvShelf.moreFrom]),
     * and so do the tokens of what it answers.
     */
    suspend fun more(token: String, endpoint: TvEndpoint): List<TvShelf> =
        TvParser.more(ask(endpoint.path) { put("continuation", token) }!!).from(endpoint)

    /**
     * A channel's page. A subscribed channel of Subscriptions ([TvParser.SUBSCRIBED_CHANNEL]) is known there by its tab
     * alone: its feed is asked first, for the channel's own id. A feed that names no channel fails as a page that would not load.
     */
    suspend fun channel(id: String): TvChannel {
        if (id.startsWith(TvParser.SUBSCRIBED_CHANNEL)) {
            val params = id.removePrefix(TvParser.SUBSCRIBED_CHANNEL)
            val feed = ask(TvEndpoint.BROWSE.path, accountOnly = true) {
                put("browseId", "FEsubscriptions")
                put("params", params)
            } ?: throw IOException("Signed out: a subscribed channel cannot be found")
            val channelId = TvParser.feedChannelId(feed) ?: throw IOException("The feed of a subscribed channel names no channel")
            return channel(channelId)
        }
        val channel = TvParser.channel(id, ask(TvEndpoint.BROWSE.path) { put("browseId", id) }!!)
        return channel.copy(shelves = channel.shelves.from(TvEndpoint.BROWSE))
    }

    suspend fun watch(videoId: String): TvWatch = TvParser.watch(videoId, ask("next") { put("videoId", videoId) }!!)

    private fun List<TvShelf>.from(endpoint: TvEndpoint) = map { it.copy(moreFrom = endpoint) }

    private fun TvPage.from(endpoint: TvEndpoint) = copy(shelves = shelves.from(endpoint))

    /**
     * Asks as the signed-in person when there is one. A 401 gets one refresh and one retry; if there is no new token or the
     * retry is refused too, the session is told it is signed out and the question is asked signed out instead (null for an
     * [accountOnly] page, which has no signed-out answer). A refresh that fails (no network, or the TV client refused) keeps
     * the sign-in: the question is asked signed out this time, and an [accountOnly] page fails as it did. The token goes in
     * the Authorization header only.
     */
    private suspend fun ask(endpoint: String, accountOnly: Boolean = false, fields: JsonObjectBuilder.() -> Unit): JsonElement? {
        val session = session ?: return if (accountOnly) null else send(endpoint, null, fields)
        val token = try {
            session.accessToken()
        } catch (e: IOException) {
            if (accountOnly) throw e
            return send(endpoint, null, fields)
        }
        if (token == null) return if (accountOnly) null else send(endpoint, null, fields)
        try {
            return send(endpoint, token, fields)
        } catch (e: TvHttpException) {
            if (e.status != 401) throw e
        }
        val fresh = try {
            session.refreshed()
        } catch (e: IOException) {
            if (accountOnly) throw e
            return send(endpoint, null, fields)
        }
        if (fresh != null) {
            try {
                return send(endpoint, fresh, fields)
            } catch (e: TvHttpException) {
                if (e.status != 401) throw e
            }
        }
        session.signedOut()
        return if (accountOnly) null else send(endpoint, null, fields)
    }

    private suspend fun send(endpoint: String, token: String?, fields: JsonObjectBuilder.() -> Unit): JsonElement {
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
        val headers = buildMap {
            put("X-YouTube-Client-Name", CLIENT_ID.toString())
            put("X-YouTube-Client-Version", CLIENT_VERSION)
            if (token != null) put("Authorization", "Bearer $token")
        }
        return Json.parseToJsonElement(transport.post(endpoint, headers, body.toString()))
    }

    companion object {
        const val CLIENT_NAME = "TVHTML5"
        const val CLIENT_ID = 7

        /** The version of the TV app the answers are shaped for; held here alone. */
        const val CLIENT_VERSION = "7.20251119.10.00"
    }
}

/** YouTube answered with a status that is not a success; the status alone, never the request or its headers. */
class TvHttpException(val status: Int) : IOException("YouTube answered $status")

/** Where the signed-in person's tokens come from; a null access token means signed out. */
interface TvSession {
    suspend fun accessToken(): String?

    /**
     * Gets a new access token with the refresh token; null if that is refused. An IOException from it (no network, say)
     * propagates and does not sign out.
     */
    suspend fun refreshed(): String?

    fun signedOut()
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
            if (!response.isSuccessful) throw TvHttpException(response.code)
            response.body.string()
        }
    }

    companion object {
        const val USER_AGENT =
            "Mozilla/5.0 (ChromiumStylePlatform) Cobalt/25.lts.30.1034943-gold (unlike Gecko), Unknown_TV_Unknown_0/Unknown (Unknown, Unknown)"
    }
}
