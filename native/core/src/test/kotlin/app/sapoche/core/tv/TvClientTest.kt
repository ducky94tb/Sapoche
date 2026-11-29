package app.sapoche.core.tv

import app.sapoche.core.InnertubeTransport
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.io.IOException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

class TvClientTest {
    private class Fake(private val answer: String) : InnertubeTransport {
        var endpoint: String? = null
        var headers: Map<String, String> = emptyMap()
        var body: JsonObject = JsonObject(emptyMap())
        override suspend fun post(endpoint: String, headers: Map<String, String>, body: String): String {
            this.endpoint = endpoint
            this.headers = headers
            this.body = Json.parseToJsonElement(body).jsonObject
            return answer
        }
    }

    private fun fixture(name: String) = checkNotNull(javaClass.getResource("/tv/$name.json")).readText()
    private fun JsonObject.client() = getValue("context").jsonObject.getValue("client").jsonObject
    private fun JsonObject.str(key: String) = getValue(key).jsonPrimitive.content

    @Test
    fun `home asks browse default as the TV client`() = runBlocking {
        val fake = Fake(fixture("home_signed_out"))
        val page = TvClient(region = { "VN" }, language = { "vi" }, transport = fake).home()
        assertEquals("browse", fake.endpoint)
        val client = fake.body.client()
        assertEquals("TVHTML5", client.str("clientName"))
        assertEquals(TvClient.CLIENT_VERSION, client.str("clientVersion"))
        assertEquals("vi", client.str("hl"))
        assertEquals("VN", client.str("gl"))
        assertEquals("default", fake.body.str("browseId"))
        assertEquals("7", fake.headers["X-YouTube-Client-Name"])
        assertEquals(TvClient.CLIENT_VERSION, fake.headers["X-YouTube-Client-Version"])
        assertNotNull(page.nudge)
        Unit
    }

    @Test
    fun `search sends the words`() = runBlocking {
        val fake = Fake(fixture("search"))
        val page = TvClient(transport = fake).search("lofi")
        assertEquals("search", fake.endpoint)
        assertEquals("lofi", fake.body.str("query"))
        assertTrue(page.shelves.isNotEmpty())
    }

    @Test
    fun `channel and watch send their ids`() = runBlocking {
        val fake = Fake(fixture("channel"))
        val client = TvClient(transport = fake)
        client.channel("UCiC2wfbkgr8DU5uOQFz9OrQ")
        assertEquals("browse", fake.endpoint)
        assertEquals("UCiC2wfbkgr8DU5uOQFz9OrQ", fake.body.str("browseId"))
        val next = Fake(fixture("next"))
        val watch = TvClient(transport = next).watch("bYxIv2ArzHY")
        assertEquals("next", next.endpoint)
        assertEquals("bYxIv2ArzHY", next.body.str("videoId"))
        assertEquals("bYxIv2ArzHY", watch.videoId)
    }

    /** Answers each question with the next of [answers], and keeps every body asked. */
    private class Script(private vararg val answers: String) : InnertubeTransport {
        val bodies = ArrayList<JsonObject>()
        override suspend fun post(endpoint: String, headers: Map<String, String>, body: String): String {
            bodies += Json.parseToJsonElement(body).jsonObject
            return answers[bodies.size - 1]
        }
    }

    private class Signed : TvSession {
        override suspend fun accessToken() = "token"
        override suspend fun refreshed() = null
        override fun signedOut() = Unit
    }

    private val feedOfOneChannel = """{"contents": {"tileRenderer": {"contentType": "TILE_CONTENT_TYPE_VIDEO", "contentId": "v1",
        "metadata": {"tileMetadataRenderer": {"title": {"simpleText": "t"}}},
        "onLongPressCommand": {"showMenuCommand": {"menu": {"menuRenderer": {"items": [{"menuNavigationItemRenderer":
          {"navigationEndpoint": {"browseEndpoint": {"browseId": "UCiC2wfbkgr8DU5uOQFz9OrQ"}}}}]}}}}}}}"""

    @Test
    fun `a subscribed channel is opened by its id, found in its subscription feed`() = runBlocking {
        val script = Script(feedOfOneChannel, fixture("channel"))
        val channel = TvClient(transport = script, session = Signed()).channel(TvParser.SUBSCRIBED_CHANNEL + "PARAMS")
        assertEquals("FEsubscriptions", script.bodies[0].str("browseId"))
        assertEquals("PARAMS", script.bodies[0].str("params"))
        assertEquals("UCiC2wfbkgr8DU5uOQFz9OrQ", script.bodies[1].str("browseId"))
        assertEquals("UCiC2wfbkgr8DU5uOQFz9OrQ", channel.id)
        assertTrue(channel.title.isNotEmpty())
    }

    @Test
    fun `a subscribed channel whose feed names no channel cannot be opened`() {
        runBlocking {
            val script = Script("""{"contents": {}}""")
            assertFailsWith<IOException> { TvClient(transport = script, session = Signed()).channel(TvParser.SUBSCRIBED_CHANNEL + "PARAMS") }
            assertEquals(1, script.bodies.size)
        }
    }

    @Test
    fun `more sends the continuation token to the endpoint it came from`() {
        runBlocking {
            // A search's rows go on through search
            val fake = Fake(fixture("more"))
            val shelves = TvClient(transport = fake).more("TOKEN", TvEndpoint.SEARCH)
            assertEquals("search", fake.endpoint)
            assertEquals("TOKEN", fake.body.str("continuation"))
            assertTrue(shelves.isNotEmpty())
            assertTrue(shelves.all { it.moreFrom == TvEndpoint.SEARCH })
            // A channel's row goes on through browse: its answer (recorded) is one untitled row that extends the asking row
            val browse = Fake(fixture("channel_more"))
            val row = TvClient(transport = browse).more("CHANNEL_TOKEN", TvEndpoint.BROWSE).single()
            assertEquals("browse", browse.endpoint)
            assertEquals("CHANNEL_TOKEN", browse.body.str("continuation"))
            assertEquals("", row.title)
            assertTrue(row.cards.size > 4, "only ${row.cards.size} cards")
            assertNotNull(row.more)
            assertEquals(TvEndpoint.BROWSE, row.moreFrom)
        }
    }

    @Test
    fun `every row says which endpoint its token goes back to`() {
        runBlocking {
            val search = TvClient(transport = Fake(fixture("search"))).search("lofi")
            assertTrue(search.shelves.any { it.more != null })
            assertTrue(search.shelves.all { it.moreFrom == TvEndpoint.SEARCH })
            val channel = TvClient(transport = Fake(fixture("channel"))).channel("UCiC2wfbkgr8DU5uOQFz9OrQ")
            assertTrue(channel.shelves.any { it.more != null })
            assertTrue(channel.shelves.all { it.moreFrom == TvEndpoint.BROWSE })
            val home = TvClient(transport = Fake(fixture("home_signed_out"))).home()
            assertTrue(home.shelves.all { it.moreFrom == TvEndpoint.BROWSE })
        }
    }

    @Test
    fun `the language follows the app`() = runBlocking {
        val fake = Fake(fixture("home_signed_out"))
        TvClient(language = { "vi" }, transport = fake).home()
        assertEquals("vi", fake.body.client().str("hl"))
    }

    private class Session(var token: String? = "ACCESS", private val refresh: String? = "FRESH") : TvSession {
        var refreshes = 0
        var signedOuts = 0

        /** Thrown by [accessToken] / [refreshed] when set: a refresh that keeps failing (no network, a refused client). */
        var accessFails: IOException? = null
        var refreshFails: IOException? = null
        override suspend fun accessToken(): String? {
            accessFails?.let { throw it }
            return token
        }
        override suspend fun refreshed(): String? {
            refreshes++
            refreshFails?.let { throw it }
            token = refresh
            return refresh
        }
        override fun signedOut() {
            signedOuts++
            token = null
        }
    }

    /** Answers each call from [steps]: a status of 200 gives the fixture, anything else throws [TvHttpException]. */
    private class Scripted(private val steps: List<Pair<Int, String>>) : InnertubeTransport {
        val seen = mutableListOf<Pair<Map<String, String>, JsonObject>>()
        override suspend fun post(endpoint: String, headers: Map<String, String>, body: String): String {
            val (status, answer) = steps[seen.size]
            seen += headers to Json.parseToJsonElement(body).jsonObject
            if (status != 200) throw TvHttpException(status)
            return answer
        }
    }

    private fun signedIn(name: String) = checkNotNull(javaClass.getResource("/tv/signed_in/$name.json")).readText()

    @Test
    fun `signed in, requests carry the bearer token`() {
        runBlocking {
            val fake = Fake(signedIn("home"))
            TvClient(transport = fake, session = Session()).home()
            assertEquals("Bearer ACCESS", fake.headers["Authorization"])
            assertTrue(!fake.body.toString().contains("ACCESS"))
        }
    }

    @Test
    fun `signed out, no Authorization header`() {
        runBlocking {
            val fake = Fake(fixture("home_signed_out"))
            TvClient(transport = fake).home()
            assertTrue("Authorization" !in fake.headers)
            val none = Fake(fixture("home_signed_out"))
            TvClient(transport = none, session = Session(token = null)).home()
            assertTrue("Authorization" !in none.headers)
        }
    }

    @Test
    fun `a 401 refreshes once and retries`() {
        runBlocking {
            val scripted = Scripted(listOf(401 to "", 200 to signedIn("home")))
            val session = Session()
            val page = TvClient(transport = scripted, session = session).home()
            assertTrue(page.shelves.isNotEmpty())
            assertEquals(1, session.refreshes)
            assertEquals(0, session.signedOuts)
            assertEquals("Bearer ACCESS", scripted.seen[0].first["Authorization"])
            assertEquals("Bearer FRESH", scripted.seen[1].first["Authorization"])
        }
    }

    @Test
    fun `a refused refresh signs out`() {
        runBlocking {
            val scripted = Scripted(listOf(401 to "", 200 to fixture("home_signed_out")))
            val session = Session(refresh = null)
            val page = TvClient(transport = scripted, session = session).home()
            assertEquals(1, session.signedOuts)
            assertEquals(1, session.refreshes)
            assertNotNull(page.nudge)
            assertTrue("Authorization" !in scripted.seen[1].first)
            // An account page answers empty, not an error
            val again = Scripted(listOf(401 to ""))
            val gone = Session(refresh = null)
            assertEquals(TvPage(emptyList()), TvClient(transport = again, session = gone).subscriptions())
            assertEquals(1, gone.signedOuts)
        }
    }

    @Test
    fun `a second 401 signs out and never refreshes twice`() {
        runBlocking {
            val scripted = Scripted(listOf(401 to "", 401 to ""))
            val session = Session()
            assertEquals(TvPage(emptyList()), TvClient(transport = scripted, session = session).history())
            assertEquals(1, session.refreshes)
            assertEquals(1, session.signedOuts)
            assertEquals(2, scripted.seen.size)
        }
    }

    @Test
    fun `other failures are not taken for a sign-out`() {
        runBlocking {
            val session = Session()
            val failed = runCatching { TvClient(transport = Scripted(listOf(500 to "")), session = session).home() }
            assertTrue(failed.exceptionOrNull() is TvHttpException)
            assertEquals(0, session.refreshes)
            assertEquals(0, session.signedOuts)
        }
    }

    @Test
    fun `each account page asks its browse id`() {
        runBlocking {
            suspend fun id(name: String, ask: suspend TvClient.() -> Any): String {
                val fake = Fake(signedIn(name))
                TvClient(transport = fake, session = Session()).ask()
                assertEquals("browse", fake.endpoint)
                assertEquals("Bearer ACCESS", fake.headers["Authorization"])
                return fake.body.str("browseId")
            }
            assertEquals("FEsubscriptions", id("subscriptions") { subscriptions() })
            assertEquals("FEhistory", id("history") { history() })
            assertEquals("FElibrary", id("library") { library() })
            assertEquals("VLWL", id("watch_later") { watchLater() })
            assertEquals("VLLL", id("liked") { liked() })
            assertEquals("VLPLabc", id("playlist") { playlist("PLabc") })
            assertEquals("FEwhat_to_watch", id("home") { page("FEwhat_to_watch") })
        }
    }

    @Test
    fun `signed out, only account pages are answered without asking`() {
        runBlocking {
            val public = Scripted(listOf(200 to signedIn("playlist")))
            TvClient(transport = public, session = Session(token = null)).playlist("PLabc")
            assertEquals(1, public.seen.size)
            assertEquals("VLPLabc", public.seen[0].second.str("browseId"))
            assertTrue("Authorization" !in public.seen[0].first)
            val none = Scripted(emptyList())
            val out = Session(token = null)
            assertEquals(TvPage(emptyList()), TvClient(transport = none, session = out).page("FEhistory"))
            assertEquals(TvPage(emptyList()), TvClient(transport = none, session = out).subscriptions())
            assertEquals(0, none.seen.size)
            // A refused refresh empties an account page but a public playlist is asked again signed out
            val again = Scripted(listOf(401 to "", 200 to signedIn("playlist")))
            TvClient(transport = again, session = Session(refresh = null)).playlist("PLabc")
            assertEquals(2, again.seen.size)
            assertTrue("Authorization" !in again.seen[1].first)
        }
    }

    @Test
    fun `a refresh that keeps failing goes on signed out and keeps the sign-in`() {
        runBlocking {
            // The token is near its expiry and its refresh fails (offline, or the TV client refused): browsing goes on
            val session = Session().apply { accessFails = IOException("unauthorized_client") }
            val public = Scripted(listOf(200 to fixture("search")))
            val page = TvClient(transport = public, session = session).search("lofi")
            assertTrue(page.shelves.isNotEmpty())
            assertEquals(1, public.seen.size)
            assertTrue("Authorization" !in public.seen[0].first)
            assertEquals(0, session.signedOuts)
            // An account page has no signed-out answer: the failure is shown as one, not as "signed out"
            val none = Scripted(emptyList())
            assertFailsWith<IOException> { TvClient(transport = none, session = session).subscriptions() }
            assertEquals(0, none.seen.size)
            assertEquals(0, session.signedOuts)
        }
    }

    @Test
    fun `a 401 whose refresh fails goes on signed out and keeps the sign-in`() {
        runBlocking {
            val session = Session().apply { refreshFails = IOException("offline") }
            val scripted = Scripted(listOf(401 to "", 200 to fixture("search")))
            val page = TvClient(transport = scripted, session = session).search("lofi")
            assertTrue(page.shelves.isNotEmpty())
            assertEquals("Bearer ACCESS", scripted.seen[0].first["Authorization"])
            assertTrue("Authorization" !in scripted.seen[1].first)
            assertEquals(1, session.refreshes)
            assertEquals(0, session.signedOuts)
            val account = Scripted(listOf(401 to ""))
            assertFailsWith<IOException> { TvClient(transport = account, session = session).history() }
            assertEquals(1, account.seen.size)
            assertEquals(0, session.signedOuts)
        }
    }
}
