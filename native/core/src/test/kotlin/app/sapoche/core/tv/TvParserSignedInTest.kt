package app.sapoche.core.tv

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** The recorded, scrubbed answers of a signed-in account (see tv/signed_in). Texts are "Text <n>" placeholders. */
class TvParserSignedInTest {
    private fun fixture(name: String): JsonElement =
        Json.parseToJsonElement(checkNotNull(javaClass.getResource("/tv/signed_in/$name.json")).readText())

    private fun page(name: String): TvPage = TvParser.page(fixture(name))

    private fun TvPage.cards() = shelves.flatMap { it.cards }

    private fun assertWellFormed(name: String) {
        val p = page(name)
        assertTrue(p.shelves.isNotEmpty(), "$name has shelves")
        for (s in p.shelves) assertTrue(s.cards.isNotEmpty(), "$name has an empty shelf")
        for (c in p.cards()) {
            assertTrue(c.id.isNotEmpty(), "$name card id")
            assertTrue(c.title.isNotEmpty(), "$name card title")
        }
        assertNull(p.nudge)
    }

    @Test
    fun `home gives shelves whose cards all have an id and a title`() {
        assertWellFormed("home")
        assertTrue(page("home").cards().any { it.kind == TvKind.VIDEO })
    }

    @Test
    fun `subscriptions gives shelves whose cards all have an id and a title`() {
        assertWellFormed("subscriptions")
        assertTrue(page("subscriptions").cards().any { it.kind == TvKind.VIDEO })
    }

    @Test
    fun `subscriptions lists the subscribed channels of its side tabs, those with new videos marked`() {
        val channels = page("subscriptions").channels
        // 100 tabs: All, a label that cannot be chosen, and 98 channels
        assertEquals(98, channels.size)
        assertTrue(channels.all { it.kind == TvKind.CHANNEL && it.id.startsWith(TvParser.SUBSCRIBED_CHANNEL) })
        val first = channels[0]
        assertEquals("Text 4", first.title)
        assertEquals(TvParser.SUBSCRIBED_CHANNEL + "opaque-7", first.id)
        assertEquals("https://example.invalid/14", first.thumbUrl)
        assertEquals(listOf(TvParser.NEW_VIDEOS), first.badges)
        assertEquals("Text 72", channels[1].title)
        assertEquals(emptyList(), channels[1].badges)
        assertEquals(66, channels.count { TvParser.NEW_VIDEOS in it.badges })
        // The feed's rows are what they were
        assertTrue(page("subscriptions").shelves.isNotEmpty())
    }

    @Test
    fun `a picture address without its scheme is given https`() {
        val text = checkNotNull(javaClass.getResource("/tv/signed_in/subscriptions.json")).readText()
            .replace("\"https://example.invalid/14\"", "\"//example.invalid/14\"")
        assertEquals("https://example.invalid/14", TvParser.page(kotlinx.serialization.json.Json.parseToJsonElement(text)).channels[0].thumbUrl)
    }

    @Test
    fun `only subscriptions has channels`() {
        for (name in listOf("home", "history", "library", "liked", "watch_later")) assertEquals(emptyList(), page(name).channels, name)
    }

    @Test
    fun `a subscribed channel's feed tells the channel's id, the one most of its videos are of`() {
        fun tile(channel: String) = """{"tileRenderer": {"contentType": "TILE_CONTENT_TYPE_VIDEO", "contentId": "v$channel",
            "metadata": {"tileMetadataRenderer": {"title": {"simpleText": "t"}}},
            "onLongPressCommand": {"showMenuCommand": {"menu": {"menuRenderer": {"items": [
              {"menuNavigationItemRenderer": {"navigationEndpoint": {"browseEndpoint": {"browseId": "$channel"}}}},
              {"menuNavigationItemRenderer": {"navigationEndpoint": {"browseEndpoint": {"browseId": "FEhistory"}}}}]}}}}}}"""
        val feed = """{"contents": {"sectionListRenderer": {"contents": [{"shelfRenderer": {"content": {"horizontalListRenderer":
            {"items": [${tile("UCaaaaaaaaaaaaaaaaaaaaaa")}, ${tile("UCbbbbbbbbbbbbbbbbbbbbbb")}, ${tile("UCaaaaaaaaaaaaaaaaaaaaaa")}]}}}}]}}}"""
        assertEquals("UCaaaaaaaaaaaaaaaaaaaaaa", TvParser.feedChannelId(kotlinx.serialization.json.Json.parseToJsonElement(feed)))
        assertNull(TvParser.feedChannelId(kotlinx.serialization.json.Json.parseToJsonElement("""{"contents": {}}""")))
    }

    @Test
    fun `history gives one row of its videos`() {
        assertWellFormed("history")
        val p = page("history")
        assertEquals(1, p.shelves.size)
        assertEquals(15, p.shelves[0].cards.size)
        assertTrue(p.cards().all { it.kind == TvKind.VIDEO })
        // The grid's own continuation token is the row's.
        assertEquals("opaque-3", p.shelves[0].more)
        // The title is the header's: tvSurfaceHeaderRenderer.title.
        assertEquals("Text 76", p.shelves[0].title)
    }

    @Test
    fun `watch later and liked give the videos of their list`() {
        for ((name, count) in listOf("watch_later" to 4, "liked" to 15)) {
            assertWellFormed(name)
            val p = page(name)
            assertEquals(1, p.shelves.size, name)
            assertEquals(count, p.shelves[0].cards.size, name)
            assertTrue(p.cards().all { it.kind == TvKind.VIDEO }, name)
        }
        assertNotNull(page("liked").shelves[0].more)
        assertEquals("Text 1", page("liked").shelves[0].title)
    }

    @Test
    fun `library gives video rows and shortcut tiles that open pages`() {
        assertWellFormed("library")
        val cards = page("library").cards()
        assertTrue(cards.any { it.kind == TvKind.VIDEO })
        val pages = cards.filter { it.kind == TvKind.PAGE }
        assertEquals(listOf("FEhistory", "FEmy_youtube", "FEplaylist_aggregation", "FEmusic_last_played"), pages.map { it.id })
        // A shortcut's title is the tileMetadataRenderer among its header's overlays.
        assertEquals("Text 1", pages[0].title)
        assertTrue(cards.none { it.kind == TvKind.CHANNEL })
    }

    @Test
    fun `a playlist gives its id, a title and its videos`() {
        val pl = TvParser.playlist("PL0000000001", fixture("playlist"))
        assertEquals("PL0000000001", pl.id)
        assertEquals("Text 1", pl.title)
        assertEquals(15, pl.cards.size)
        assertTrue(pl.cards.all { it.kind == TvKind.VIDEO && it.id.isNotEmpty() && it.title.isNotEmpty() })
        assertNotNull(pl.more)
    }

    @Test
    fun `a playlist card keeps its playlist id`() {
        val card = TvParser.card(
            Json.parseToJsonElement(
                """{"tileRenderer":{"contentId":"PL0000000009","contentType":"TILE_CONTENT_TYPE_PLAYLIST",
                   "metadata":{"tileMetadataRenderer":{"title":{"simpleText":"A list"}}}}}""",
            ),
        )
        assertEquals(TvKind.PLAYLIST, card?.kind)
        assertEquals("PL0000000009", card?.id)
    }

    @Test
    fun `an unknown signed-in answer gives no shelves`() {
        val root = Json.parseToJsonElement("""{"contents":{}}""")
        assertTrue(TvParser.page(root).shelves.isEmpty())
        val pl = TvParser.playlist("PLx", root)
        assertTrue(pl.cards.isEmpty())
        assertNull(pl.more)
    }
}
