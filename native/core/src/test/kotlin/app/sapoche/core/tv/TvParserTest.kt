package app.sapoche.core.tv

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class TvParserTest {
    private fun json(text: String): JsonElement = Json.parseToJsonElement(text)
    private fun fixture(name: String): JsonElement =
        json(checkNotNull(javaClass.getResource("/tv/$name.json")).readText())

    private fun lockup(
        type: String,
        id: String = "bYxIv2ArzHY",
        overlay: String = """{"thumbnailBottomOverlayViewModel":{"badges":[{"thumbnailBadgeViewModel":{"text":"5:01:09"}}]}}""",
    ) = json(
        """
        {"lockupViewModel":{
          "contentId":"$id","contentType":"$type",
          "contentImage":{"thumbnailViewModel":{"image":{"sources":[
            {"url":"https://i.ytimg.com/small.jpg","width":320},{"url":"https://i.ytimg.com/big.jpg","width":640}]},
            "overlays":[$overlay]}},
          "metadata":{"lockupMetadataViewModel":{"title":{"content":"A title"},
            "metadata":{"contentMetadataViewModel":{"metadataRows":[
              {"metadataParts":[{"text":{"content":"chill chill journal"}}]},
              {"metadataParts":[{"text":{"content":"10K views"}},{"text":{"content":"1 day ago"}}],
               "badges":[{"badgeViewModel":{"badgeText":"New"}},{"badgeViewModel":{"badgeText":"4K"}}]}]}}}},
          "rendererContext":{"commandContext":{"onLongPress":{"innertubeCommand":{"showMenuCommand":{"menu":{"menuRenderer":{"items":[
            {"menuNavigationItemRenderer":{"text":{"runs":[{"text":"Go to channel"}]},
             "navigationEndpoint":{"browseEndpoint":{"browseId":"UCiC2wfbkgr8DU5uOQFz9OrQ"}}}}]}}}}}}}}}
        """,
    )

    private fun tile(type: String = "TILE_CONTENT_TYPE_VIDEO", style: String = "DEFAULT", resume: String = "") = json(
        """
        {"tileRenderer":{"contentId":"bYxIv2ArzHY","contentType":"$type",
          "header":{"tileHeaderRenderer":{"thumbnail":{"thumbnails":[
            {"url":"https://i.ytimg.com/small.jpg","width":320},{"url":"https://i.ytimg.com/big.jpg","width":640}]},
            "thumbnailOverlays":[
              {"thumbnailOverlayTimeStatusRenderer":{"text":{"simpleText":"5:01:09"},"style":"$style"}}$resume]}},
          "metadata":{"tileMetadataRenderer":{"title":{"simpleText":"A title"},"lines":[
            {"lineRenderer":{"items":[{"lineItemRenderer":{"text":{"runs":[{"text":"chill chill journal",
              "navigationEndpoint":{"browseEndpoint":{"browseId":"UCiC2wfbkgr8DU5uOQFz9OrQ"}}}]}}}]}},
            {"lineRenderer":{"items":[
              {"lineItemRenderer":{"badge":{"metadataBadgeRenderer":{"label":"New"}}}},
              {"lineItemRenderer":{"badge":{"metadataBadgeRenderer":{"label":"4K"}}}},
              {"lineItemRenderer":{"text":{"simpleText":"10K views"}}},
              {"lineItemRenderer":{"text":{"simpleText":"•"}}},
              {"lineItemRenderer":{"text":{"simpleText":"1 day ago"}}}]}}]}}}}
        """,
    )

    private fun TvShelf?.allCards(): List<TvCard> = this?.cards.orEmpty()

    @Test
    fun `a lockup video gives its id, title, channel, channel id, views, age, duration and badges`() {
        val card = assertNotNull(TvParser.card(lockup("LOCKUP_CONTENT_TYPE_VIDEO")))
        assertEquals(
            TvCard(
                kind = TvKind.VIDEO,
                id = "bYxIv2ArzHY",
                title = "A title",
                channel = "chill chill journal",
                channelId = "UCiC2wfbkgr8DU5uOQFz9OrQ",
                thumbUrl = "https://i.ytimg.com/big.jpg",
                duration = "5:01:09",
                views = "10K views",
                age = "1 day ago",
                badges = listOf("New", "4K"),
            ),
            card,
        )
    }

    @Test
    fun `a lockup with the live badge is LIVE`() {
        val live = """{"thumbnailBottomOverlayViewModel":{"badges":[{"thumbnailBadgeViewModel":{"text":"LIVE","badgeStyle":"THUMBNAIL_OVERLAY_BADGE_STYLE_LIVE"}}]}}"""
        val card = assertNotNull(TvParser.card(lockup("LOCKUP_CONTENT_TYPE_VIDEO", overlay = live)))
        assertEquals(TvKind.LIVE, card.kind)
        assertNull(card.duration)
    }

    @Test
    fun `a lockup short is SHORT`() {
        assertEquals(TvKind.SHORT, TvParser.card(lockup("LOCKUP_CONTENT_TYPE_SHORT"))?.kind)
    }

    @Test
    fun `a lockup playlist is PLAYLIST`() {
        assertEquals(TvKind.PLAYLIST, TvParser.card(lockup("LOCKUP_CONTENT_TYPE_PLAYLIST"))?.kind)
    }

    @Test
    fun `a tile video gives the same fields, and its resume percent`() {
        val resume = """,{"thumbnailOverlayResumePlaybackRenderer":{"percentDurationWatched":40}}"""
        val card = assertNotNull(TvParser.card(tile(resume = resume)))
        assertEquals(
            TvCard(
                kind = TvKind.VIDEO,
                id = "bYxIv2ArzHY",
                title = "A title",
                channel = "chill chill journal",
                channelId = "UCiC2wfbkgr8DU5uOQFz9OrQ",
                thumbUrl = "https://i.ytimg.com/big.jpg",
                duration = "5:01:09",
                views = "10K views",
                age = "1 day ago",
                resumePercent = 40,
                badges = listOf("New", "4K"),
            ),
            card,
        )
    }

    @Test
    fun `a tile with the LIVE time status is LIVE`() {
        assertEquals(TvKind.LIVE, TvParser.card(tile(style = "LIVE"))?.kind)
    }

    @Test
    fun `an unknown card gives null`() {
        assertNull(TvParser.card(json("""{"somethingElseRenderer":{"contentId":"x"}}""")))
        assertNull(TvParser.card(json("""{"tileRenderer":{"contentType":"TILE_CONTENT_TYPE_VIDEO"}}""")))
    }

    @Test
    fun `an answer with nothing known in it gives no shelves`() {
        assertEquals(TvPage(emptyList(), null), TvParser.page(json("{}")))
    }

    @Test
    fun `the signed-out home is a nudge and no shelves`() {
        val page = TvParser.page(fixture("home_signed_out"))
        assertTrue(page.shelves.isEmpty())
        assertEquals("Make YouTube your own", page.nudge?.title)
    }

    @Test
    fun `search gives shelves whose cards all have an id and a title`() {
        val page = TvParser.page(fixture("search"))
        assertEquals("Search results for lofi", page.shelves.first().title)
        val cards = page.shelves.flatMap { it.cards }
        assertTrue(cards.all { it.id.isNotEmpty() && it.title.isNotEmpty() })
        assertTrue(cards.any { it.kind == TvKind.VIDEO })
        assertTrue(cards.any { it.kind == TvKind.SHORT })
        assertTrue(cards.filter { it.kind == TvKind.VIDEO }.any { it.channelId != null })
    }

    @Test
    fun `a channel gives its title, handle and shelves`() {
        val channel = TvParser.channel("UCiC2wfbkgr8DU5uOQFz9OrQ", fixture("channel"))
        assertEquals("chill chill journal", channel.title)
        assertEquals("@chillchilljournal", channel.handle)
        assertNotNull(channel.avatarUrl)
        assertTrue("Videos" in channel.shelves.map { it.title })
    }

    @Test
    fun `watch gives the title, the owner and related shelves`() {
        val watch = TvParser.watch("bYxIv2ArzHY", fixture("next"))
        assertEquals("bYxIv2ArzHY", watch.videoId)
        assertTrue(watch.title.isNotEmpty())
        assertEquals("chill chill journal", watch.channel)
        assertEquals("UCiC2wfbkgr8DU5uOQFz9OrQ", watch.channelId)
        assertTrue(watch.related.isNotEmpty())
        assertTrue(watch.related.all { it.cards.isNotEmpty() })
    }

    @Test
    fun `a row continuation gives its cards and the next token`() {
        val answer = json(
            """
            {"continuationContents":{"horizontalListContinuation":{
              "items":[${lockup("LOCKUP_CONTENT_TYPE_VIDEO")}],
              "continuations":[{"nextContinuationData":{"continuation":"NEXT"}}]}}}
            """,
        )
        val shelf = assertNotNull(TvParser.more(answer))
        assertEquals(listOf("bYxIv2ArzHY"), shelf.cards.map { it.id })
        assertEquals("NEXT", shelf.more)
    }

    @Test
    fun `a recorded row continuation gives its rows, the first with its cards and next token`() {
        val answer = fixture("more")
        val shelf = assertNotNull(TvParser.more(answer))
        assertTrue(shelf.allCards().all { it.id.isNotEmpty() && it.title.isNotEmpty() })
        assertTrue(shelf.cards.isNotEmpty())
        assertNotNull(shelf.more)
        assertTrue(TvParser.moreShelves(answer).size >= 2)
    }

    @Test
    fun `a continuation with nothing in it gives null`() {
        assertNull(TvParser.more(json("{}")))
    }
}
