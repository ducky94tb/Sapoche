package app.sapoche.core.tv

import app.sapoche.core.InnertubeRefused
import org.schabi.newpipe.extractor.exceptions.ContentNotAvailableException
import java.io.IOException
import java.net.UnknownHostException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class TvEmbedTest {

    @Test
    fun `a video or a short that failed goes to the embedded player`() {
        val refused = IOException("wrapped", ContentNotAvailableException("x: This video is not available", IllegalStateException("No audio")))
        assertTrue(TvPlayback.embeds(TvKind.VIDEO, refused))
        assertTrue(TvPlayback.embeds(TvKind.SHORT, InnertubeRefused("unavailable", "UNPLAYABLE")))
        assertTrue(TvPlayback.embeds(TvKind.VIDEO, IOException("Could not get a working stream for x after 3 attempts")))
    }

    @Test
    fun `without a network nothing goes to the embedded player`() {
        assertFalse(TvPlayback.embeds(TvKind.VIDEO, IOException("failed", UnknownHostException("www.youtube.com"))))
    }

    @Test
    fun `a live stream, a playlist or a channel does not go to the embedded player`() {
        for (kind in listOf(TvKind.LIVE, TvKind.PLAYLIST, TvKind.CHANNEL, TvKind.PAGE)) {
            assertFalse(TvPlayback.embeds(kind, InnertubeRefused("unavailable", "UNPLAYABLE")), "$kind")
        }
    }

    @Test
    fun `the page plays the video from where it is asked to, through YouTube's player API`() {
        val page = TvEmbed.page("X2EKIOWWDnA", startSeconds = 75)
        assertTrue("https://www.youtube.com/iframe_api" in page)
        assertTrue("videoId: 'X2EKIOWWDnA'" in page)
        assertTrue("start: 75" in page)
        assertTrue("autoplay: 1" in page)
        assertTrue("origin: '${TvEmbed.ORIGIN}'" in page)
    }

    @Test
    fun `seeks in a row build on the one still under way, not on the player's old time`() {
        val page = TvEmbed.page("X2EKIOWWDnA", startSeconds = 0)
        assertTrue("var from = pendingSeek != null ? pendingSeek : player.getCurrentTime();" in page)
    }

    @Test
    fun `an id that is not a YouTube video id is refused, as it goes inside the page's script`() {
        for (bad in listOf("X2EKIOWWDn", "X2EKIOWWDnAA", "abc'+alert(1)", "X2EKIOWW DnA", "")) {
            assertFailsWith<IllegalArgumentException>(bad) { TvEmbed.page(bad, 0) }
        }
    }

    @Test
    fun `a negative start is the beginning`() {
        assertTrue("start: 0" in TvEmbed.page("X2EKIOWWDnA", startSeconds = -5))
    }

    @Test
    fun `the page's messages are read as events`() {
        assertEquals(TvEmbedEvent.Ready, TvEmbed.event("ready"))
        assertEquals(TvEmbedEvent.Playing(true), TvEmbed.event("state 1"))
        assertEquals(TvEmbedEvent.Playing(true), TvEmbed.event("state 3"))
        assertEquals(TvEmbedEvent.Playing(false), TvEmbed.event("state 2"))
        assertEquals(TvEmbedEvent.Ended, TvEmbed.event("state 0"))
        assertEquals(TvEmbedEvent.Progress(83_500, 600_000), TvEmbed.event("time 83.5 600"))
        assertEquals(TvEmbedEvent.Failed(150), TvEmbed.event("error 150"))
    }

    @Test
    fun `a message the page should not send is nothing`() {
        for (odd in listOf("", "state", "state x", "time 1", "error", "hello", "state -1", "state 5")) {
            assertNull(TvEmbed.event(odd), odd)
        }
    }

    @Test
    fun `each error of YouTube's player is told in the detail line`() {
        assertEquals("embedded player error 150: the owner does not allow this video outside YouTube", TvEmbed.detail(150))
        assertEquals("embedded player error 101: the owner does not allow this video outside YouTube", TvEmbed.detail(101))
        assertEquals("embedded player error 100: the video was removed or is private", TvEmbed.detail(100))
        assertEquals("embedded player error 153: YouTube did not accept the player's set-up", TvEmbed.detail(153))
        assertEquals("embedded player error 5: the TV's web player cannot play this video", TvEmbed.detail(5))
        assertEquals("embedded player error 2: the video id was not accepted", TvEmbed.detail(2))
        assertEquals("embedded player error 7", TvEmbed.detail(7))
    }
}
