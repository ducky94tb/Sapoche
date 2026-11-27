package app.sapoche.core.tv

import app.sapoche.core.OkHttpDownloader
import app.sapoche.core.at
import app.sapoche.core.string
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.IOException
import java.net.URLEncoder

/** The OAuth client YouTube's own TV app uses; read from its page at run time, never kept in the source. */
data class TvClientCredentials(val id: String, val secret: String)

data class TvDeviceCode(
    val deviceCode: String,
    val userCode: String,
    val verificationUrl: String,
    val expiresInSec: Int,
    val intervalSec: Int,
)

data class TvTokens(val accessToken: String, val refreshToken: String, val expiresAtMs: Long)

sealed interface TvPoll {
    data object Pending : TvPoll
    data class SlowDown(val intervalSec: Int) : TvPoll
    data class Approved(val tokens: TvTokens) : TvPoll
    data object Expired : TvPoll
    data object Denied : TvPoll
}

/** Posts [json] to [url]; answers the HTTP status and the body. */
fun interface TvAuthTransport {
    suspend fun post(url: String, json: String): Pair<Int, String>
}

/** The refresh token was refused: the person has to sign in again. */
class TvSignedOut(message: String) : Exception(message)

/**
 * Signs in to YouTube with a code, as its TV app does. Not a documented API and can change.
 * No token, device code or client secret is ever put in a message, log or exception.
 */
class TvAuth(
    private val transport: TvAuthTransport,
    private val page: suspend () -> String,
    private val cached: TvClientCredentials?,
    private val now: () -> Long,
) {
    /** From the TV page, else the last good pair; [IOException] when neither exists. */
    suspend fun credentials(): TvClientCredentials {
        val fresh = try {
            parseCredentials(page())
        } catch (_: IOException) {
            null
        }
        return fresh ?: cached ?: throw IOException("No YouTube TV client found")
    }

    suspend fun deviceCode(deviceId: String): TvDeviceCode {
        val c = credentials()
        val body = buildJsonObject {
            put("client_id", c.id)
            put("scope", SCOPE)
            put("device_id", deviceId)
            put("device_model", DEVICE_MODEL)
        }
        val (status, text) = transport.post(DEVICE_CODE_URL, body.toString())
        if (status !in 200..299) throw IOException("YouTube answered $status")
        val json = parse(text)
        return TvDeviceCode(
            deviceCode = json.at("device_code").string() ?: throw IOException("No device code"),
            userCode = json.at("user_code").string() ?: throw IOException("No user code"),
            verificationUrl = json.at("verification_url").string() ?: DEFAULT_VERIFICATION_URL,
            expiresInSec = json.at("expires_in").int() ?: 1800,
            intervalSec = json.at("interval").int() ?: 5,
        )
    }

    suspend fun poll(code: TvDeviceCode): TvPoll {
        val c = credentials()
        val body = buildJsonObject {
            put("client_id", c.id)
            put("client_secret", c.secret)
            put("code", code.deviceCode)
            put("grant_type", DEVICE_GRANT)
        }
        val (status, text) = transport.post(TOKEN_URL, body.toString())
        val json = parse(text)
        if (status in 200..299 && json.at("access_token").string() != null) {
            return TvPoll.Approved(tokens(json, oldRefresh = null))
        }
        return when (json.at("error").string()) {
            "authorization_pending" -> TvPoll.Pending
            "slow_down" -> TvPoll.SlowDown(code.intervalSec + 5)
            "expired_token" -> TvPoll.Expired
            "access_denied" -> TvPoll.Denied
            else -> throw IOException("YouTube answered $status")
        }
    }

    suspend fun refresh(refreshToken: String): TvTokens {
        val c = credentials()
        val body = buildJsonObject {
            put("client_id", c.id)
            put("client_secret", c.secret)
            put("refresh_token", refreshToken)
            put("grant_type", "refresh_token")
        }
        val (status, text) = transport.post(TOKEN_URL, body.toString())
        if (status == 400 || status == 401) throw TvSignedOut("YouTube refused the sign-in ($status)")
        if (status !in 200..299) throw IOException("YouTube answered $status")
        return tokens(parse(text), oldRefresh = refreshToken)
    }

    suspend fun revoke(refreshToken: String) {
        val token = URLEncoder.encode(refreshToken, "UTF-8")
        transport.post("$REVOKE_URL?token=$token", "{}")
    }

    private fun tokens(json: JsonElement?, oldRefresh: String?): TvTokens {
        val access = json.at("access_token").string() ?: throw IOException("No access token")
        val refresh = json.at("refresh_token").string() ?: oldRefresh ?: throw IOException("No refresh token")
        val expiresIn = json.at("expires_in").int() ?: 3600
        return TvTokens(access, refresh, now() + expiresIn * 1000L)
    }

    private fun parse(text: String): JsonElement? = try {
        Json.parseToJsonElement(text)
    } catch (_: Exception) {
        null
    }

    private fun JsonElement?.int(): Int? = (this as? JsonPrimitive)?.content?.toIntOrNull()

    companion object {
        const val DEVICE_CODE_URL = "https://www.youtube.com/o/oauth2/device/code"
        const val TOKEN_URL = "https://www.youtube.com/o/oauth2/token"
        const val REVOKE_URL = "https://oauth2.googleapis.com/revoke"
        const val TV_PAGE_URL = "https://www.youtube.com/tv"
        const val SCOPE = "http://gdata.youtube.com https://www.googleapis.com/auth/youtube-paid-content"
        const val DEVICE_MODEL = "ytlr::"
        const val DEVICE_GRANT = "http://oauth.net/grant_type/device/1.0"
        private const val DEFAULT_VERIFICATION_URL = "https://www.google.com/device"

        private val CREDENTIALS = Regex("""clientId:"([^"]+)",u:"([^"]+)"""")

        /** The first client id and secret pair in the TV page. */
        fun parseCredentials(page: String): TvClientCredentials? =
            CREDENTIALS.find(page)?.let { TvClientCredentials(it.groupValues[1], it.groupValues[2]) }
    }
}

class OkHttpTvAuthTransport(private val client: OkHttpClient = OkHttpDownloader.defaultClient()) : TvAuthTransport {
    override suspend fun post(url: String, json: String): Pair<Int, String> = withContext(Dispatchers.IO) {
        val request = Request.Builder()
            .url(url)
            .header("User-Agent", OkHttpTvTransport.USER_AGENT)
            .post(json.toRequestBody("application/json".toMediaType()))
            .build()
        client.newCall(request).execute().use { it.code to it.body.string() }
    }

    /** The TV page the client pair is read from, fetched with the TV user agent. */
    suspend fun fetchPage(): String = withContext(Dispatchers.IO) {
        val request = Request.Builder()
            .url(TvAuth.TV_PAGE_URL)
            .header("User-Agent", OkHttpTvTransport.USER_AGENT)
            .build()
        client.newCall(request).execute().use { response ->
            if (!response.isSuccessful) throw IOException("YouTube answered ${response.code}")
            response.body.string()
        }
    }
}
