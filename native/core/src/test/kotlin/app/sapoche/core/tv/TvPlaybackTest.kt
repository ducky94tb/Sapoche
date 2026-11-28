package app.sapoche.core.tv

import app.sapoche.core.InnertubeRefused
import org.schabi.newpipe.extractor.exceptions.AgeRestrictedContentException
import org.schabi.newpipe.extractor.exceptions.ContentNotAvailableException
import org.schabi.newpipe.extractor.exceptions.ContentNotSupportedException
import org.schabi.newpipe.extractor.exceptions.PaidContentException
import org.schabi.newpipe.extractor.exceptions.PrivateContentException
import java.io.IOException
import java.net.UnknownHostException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class TvPlaybackTest {
    @Test
    fun `the ceiling is the display's height when none is stored`() {
        assertEquals(2160, TvPlayback.ceiling(display = 2160, stored = 0))
    }

    @Test
    fun `a stored ceiling below the display lowers it`() {
        assertEquals(720, TvPlayback.ceiling(display = 1080, stored = 720))
    }

    @Test
    fun `a stored ceiling above the display does not raise it`() {
        assertEquals(1080, TvPlayback.ceiling(display = 1080, stored = 2160))
    }

    @Test
    fun `a live card opens the not-yet message without resolving`() {
        assertEquals(TvRefusal.LIVE_NOT_YET, TvPlayback.refusal(TvKind.LIVE, null))
    }

    @Test
    fun `a refused video gives the cannot-play-here message`() {
        assertEquals(
            TvRefusal.CANNOT_PLAY_HERE,
            TvPlayback.refusal(TvKind.VIDEO, InnertubeRefused("Sign in to confirm your age", "LOGIN_REQUIRED")),
        )
        assertEquals(TvRefusal.CANNOT_PLAY_HERE, TvPlayback.refusal(TvKind.VIDEO, InnertubeRefused("Video unavailable", "UNPLAYABLE")))
        assertEquals(TvRefusal.CANNOT_PLAY_HERE, TvPlayback.refusal(TvKind.VIDEO, InnertubeRefused("Something went wrong", "ERROR")))
    }

    @Test
    fun `the fallback library's refusals count too`() {
        val refusals = listOf(
            ContentNotAvailableException("This video is not available"),
            AgeRestrictedContentException("Age restricted"),
            PrivateContentException("This video is private"),
            PaidContentException("This video is a paid one"),
            ContentNotSupportedException("Live streams are not supported"),
        )
        for (error in refusals) {
            assertEquals(TvRefusal.CANNOT_PLAY_HERE, TvPlayback.refusal(TvKind.VIDEO, error), error.javaClass.simpleName)
            // As the app's stream cache and the player hand it on: wrapped, once or twice
            val wrapped = IOException("player error", IOException("cannot be played", error))
            assertEquals(TvRefusal.CANNOT_PLAY_HERE, TvPlayback.refusal(TvKind.VIDEO, wrapped), "wrapped ${error.javaClass.simpleName}")
        }
    }

    @Test
    fun `no network is told apart`() {
        assertEquals(TvRefusal.NO_NETWORK, TvPlayback.refusal(TvKind.VIDEO, UnknownHostException("www.youtube.com")))
        val wrapped = IOException("No network to get abc", IOException("resolve failed", UnknownHostException("www.youtube.com")))
        assertEquals(TvRefusal.NO_NETWORK, TvPlayback.refusal(TvKind.VIDEO, wrapped))
    }

    @Test
    fun `a playable video has no refusal`() {
        assertNull(TvPlayback.refusal(TvKind.VIDEO, null))
        assertNull(TvPlayback.refusal(TvKind.SHORT, null))
    }

    @Test
    fun `a live card is not resolved whatever else went wrong`() {
        assertEquals(TvRefusal.LIVE_NOT_YET, TvPlayback.refusal(TvKind.LIVE, UnknownHostException("www.youtube.com")))
    }

    @Test
    fun `a playlist or a channel is not a video to play`() {
        assertEquals(TvRefusal.CANNOT_PLAY_HERE, TvPlayback.refusal(TvKind.PLAYLIST, null))
        assertEquals(TvRefusal.CANNOT_PLAY_HERE, TvPlayback.refusal(TvKind.CHANNEL, null))
    }

    @Test
    fun `an error that says nothing still stops the video`() {
        assertEquals(TvRefusal.CANNOT_PLAY_HERE, TvPlayback.refusal(TvKind.VIDEO, IOException("Could not get a working stream")))
    }

    @Test
    fun `only an error that may pass is worth another try`() {
        assertTrue(TvPlayback.worthRetrying(IOException("Response code: 403")))
        assertFalse(TvPlayback.worthRetrying(IOException("wrapped", PrivateContentException("private"))))
        assertFalse(TvPlayback.worthRetrying(InnertubeRefused("Video unavailable", "UNPLAYABLE")))
        assertFalse(TvPlayback.worthRetrying(IOException("wrapped", UnknownHostException("www.youtube.com"))))
    }

    @Test
    fun `a decoder error while HDR plays is answered by playing on without HDR`() {
        // Media3's ERROR_CODE_DECODER_INIT_FAILED (4001) and DECODING_FORMAT_EXCEEDS_CAPABILITIES (4004)
        assertTrue(TvPlayback.dropHdr(errorCode = 4001, playingHdr = true, hdrOn = true))
        assertTrue(TvPlayback.dropHdr(errorCode = 4004, playingHdr = true, hdrOn = true))
    }

    @Test
    fun `HDR is dropped only once, only for a decoder error, only while HDR plays`() {
        assertFalse(TvPlayback.dropHdr(errorCode = 4001, playingHdr = true, hdrOn = false))
        assertFalse(TvPlayback.dropHdr(errorCode = 4001, playingHdr = false, hdrOn = true))
        // ERROR_CODE_IO_BAD_HTTP_STATUS (2004): the streams', not the decoder's
        assertFalse(TvPlayback.dropHdr(errorCode = 2004, playingHdr = true, hdrOn = true))
    }

    @Test
    fun aDecoderErrorAbove1080pStepsDownTo1080p() {
        assertEquals(1080, TvPlayback.stepDown(4001, failedHeight = 2160, heights = listOf(2160, 1440, 1080, 720, 360)))
    }

    @Test
    fun aDecoderErrorAt1080pStepsToTheNextLowerHeight() {
        assertEquals(720, TvPlayback.stepDown(4003, failedHeight = 1080, heights = listOf(2160, 1080, 720, 360)))
    }

    @Test
    fun without1080pItStepsToTheTallestBelowWhatFailed() {
        assertEquals(720, TvPlayback.stepDown(4001, failedHeight = 1440, heights = listOf(1440, 720, 360)))
    }

    @Test
    fun atTheLowestHeightThereIsNothingToStepDownTo() {
        assertNull(TvPlayback.stepDown(4001, failedHeight = 360, heights = listOf(1080, 720, 360)))
    }

    @Test
    fun anErrorThatIsNotTheDecodersDoesNotStepDown() {
        assertNull(TvPlayback.stepDown(2004, failedHeight = 2160, heights = listOf(2160, 1080, 720)))
    }

    @Test
    fun onlyAVideoFormatIsThePicture() {
        assertTrue(TvPlayback.isPicture("video/avc"))
        assertTrue(TvPlayback.isPicture("video/x-vnd.on2.vp9"))
        assertTrue(TvPlayback.isPicture("video/av01"))
        // An audio decoder's error goes the normal retry and refusal way, never a lower picture
        assertFalse(TvPlayback.isPicture("audio/opus"))
        assertFalse(TvPlayback.isPicture("audio/mp4a-latm"))
        assertFalse(TvPlayback.isPicture("text/vtt"))
        assertFalse(TvPlayback.isPicture(null))
    }
}
