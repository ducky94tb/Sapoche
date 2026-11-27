package app.sapoche.core.tv

import app.sapoche.core.InnertubeTransport
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.test.Test
import kotlin.test.assertEquals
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
}
