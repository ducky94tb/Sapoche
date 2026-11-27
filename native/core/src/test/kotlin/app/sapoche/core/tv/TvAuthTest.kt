package app.sapoche.core.tv

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.io.IOException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertTrue

class TvAuthTest {
    private val creds = TvClientCredentials("test-id.apps.googleusercontent.com", "test-secret")
    private val snippet = javaClass.getResource("/tv/tv_page_snippet.html")!!.readText()

    private class Fake(var status: Int = 200, var body: String = "{}") : TvAuthTransport {
        val calls = mutableListOf<Pair<String, String>>()
        override suspend fun post(url: String, json: String): Pair<Int, String> {
            calls += url to json
            return status to body
        }
    }

    private fun auth(fake: Fake, cached: TvClientCredentials? = creds, now: Long = 1_000L) =
        TvAuth(fake, { snippet }, cached) { now }

    private fun field(json: String, key: String) = Json.parseToJsonElement(json).jsonObject[key]?.jsonPrimitive?.content

    private val code = TvDeviceCode("dev-code", "ABC-DEF", "https://www.google.com/device", 1800, 5)

    @Test
    fun `credentials are read from the TV page`() = runBlocking<Unit> {
        assertEquals(creds, auth(Fake(), cached = null).credentials())
        assertEquals(creds, TvAuth.parseCredentials(snippet))
        assertNull(TvAuth.parseCredentials("nothing here"))
    }

    @Test
    fun `the cached pair is used when the page has none`() = runBlocking<Unit> {
        val cached = TvClientCredentials("old-id", "old-secret")
        assertEquals(cached, TvAuth(Fake(), { "<html></html>" }, cached) { 0 }.credentials())
        assertEquals(cached, TvAuth(Fake(), { throw IOException("offline") }, cached) { 0 }.credentials())
        assertFailsWith<IOException> { TvAuth(Fake(), { "" }, null) { 0 }.credentials() }
        Unit
    }

    @Test
    fun `a device code request sends the client id, scope, device id and model`() = runBlocking<Unit> {
        val fake = Fake(body = """{"device_code":"dev-code","user_code":"ABC-DEF","expires_in":1800,"interval":5,"verification_url":"https://www.google.com/device"}""")
        val got = auth(fake).deviceCode("device-uuid")
        assertEquals(code, got)
        val (url, json) = fake.calls.single()
        assertEquals("https://www.youtube.com/o/oauth2/device/code", url)
        assertEquals("test-id.apps.googleusercontent.com", field(json, "client_id"))
        assertEquals("http://gdata.youtube.com https://www.googleapis.com/auth/youtube-paid-content", field(json, "scope"))
        assertEquals("device-uuid", field(json, "device_id"))
        assertEquals("ytlr::", field(json, "device_model"))
    }

    @Test
    fun `pending, slow_down, expired and denied are told apart`() = runBlocking<Unit> {
        suspend fun poll(error: String) = auth(Fake(400, """{"error":"$error"}""")).poll(code)
        assertEquals(TvPoll.Pending, poll("authorization_pending"))
        assertEquals(TvPoll.SlowDown(10), poll("slow_down"))
        assertEquals(TvPoll.Expired, poll("expired_token"))
        assertEquals(TvPoll.Denied, poll("access_denied"))
    }

    @Test
    fun `approval gives tokens with their expiry`() = runBlocking<Unit> {
        val fake = Fake(body = """{"access_token":"at","refresh_token":"rt","expires_in":3600}""")
        val got = auth(fake, now = 5_000L).poll(code)
        assertEquals(TvPoll.Approved(TvTokens("at", "rt", 5_000L + 3_600_000L)), got)
        val (url, json) = fake.calls.single()
        assertEquals("https://www.youtube.com/o/oauth2/token", url)
        assertEquals("dev-code", field(json, "code"))
        assertEquals("test-secret", field(json, "client_secret"))
        assertEquals("http://oauth.net/grant_type/device/1.0", field(json, "grant_type"))
    }

    @Test
    fun `a refresh keeps the old refresh token when none comes back`() = runBlocking<Unit> {
        val fake = Fake(body = """{"access_token":"at2","expires_in":100}""")
        val got = auth(fake, now = 0L).refresh("old-rt")
        assertEquals(TvTokens("at2", "old-rt", 100_000L), got)
        val (_, json) = fake.calls.single()
        assertEquals("refresh_token", field(json, "grant_type"))
        assertEquals("old-rt", field(json, "refresh_token"))
    }

    @Test
    fun `a refused refresh is TvSignedOut`() = runBlocking<Unit> {
        val e = assertFailsWith<TvSignedOut> { auth(Fake(400, """{"error":"invalid_grant"}""")).refresh("secret-rt") }
        assertTrue(!e.message.orEmpty().contains("secret-rt"))
        assertFailsWith<IOException> { auth(Fake(500, "oops")).refresh("secret-rt") }
        Unit
    }

    @Test
    fun `revoke posts the token to the revoke URL`() = runBlocking<Unit> {
        val fake = Fake()
        auth(fake).revoke("rt value")
        val (url, _) = fake.calls.single()
        assertEquals("https://oauth2.googleapis.com/revoke?token=rt+value", url)
    }
}
