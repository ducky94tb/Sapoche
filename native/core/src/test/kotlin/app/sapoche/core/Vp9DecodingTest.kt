package app.sapoche.core

import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class Vp9DecodingTest {
    private fun vp9(height: Int, codec: String, width: Int = 0, fps: Int = 0) =
        VideoSource("http://v/$height/$codec", height, "WEBM", codec, 10_000, 1L, height, width = width, fps = fps)

    private val sdr2160 = vp9(2160, "vp09.00.51.08")
    private val hdr2160 = vp9(2160, "vp09.02.51.10.01.09.16.09.00")

    /** A decoder that takes up to [maxHeight] (16:9) at up to [maxFps], listing [profiles]. */
    private fun decoder(maxHeight: Int, vararg profiles: Int, maxFps: Double = 60.0) =
        Vp9Decoder(profiles.toSet()) { width, height, fps -> height <= maxHeight && width <= maxHeight * 16 / 9 && fps <= maxFps }

    @Test
    fun `an SDR stream plays on a decoder that takes its size and rate, whatever profiles it lists`() {
        assertTrue(Vp9Decoding.plays(sdr2160, listOf(decoder(2160))))
        assertFalse(Vp9Decoding.plays(sdr2160, listOf(decoder(1080))))
    }

    @Test
    fun `an HDR stream needs a decoder that lists a Profile 2 HDR profile`() {
        assertFalse(Vp9Decoding.plays(hdr2160, listOf(decoder(2160))))
        // Profile 2 without HDR (VP9Profile2 = 0x4) is not enough
        assertFalse(Vp9Decoding.plays(hdr2160, listOf(decoder(2160, 0x4))))
        assertTrue(Vp9Decoding.plays(hdr2160, listOf(decoder(2160, Vp9Decoding.PROFILE2_HDR))))
        assertTrue(Vp9Decoding.plays(hdr2160, listOf(decoder(2160, Vp9Decoding.PROFILE2_HDR10_PLUS))))
    }

    @Test
    fun `the decoder with the HDR profile must also take the size`() {
        val small = decoder(1080, Vp9Decoding.PROFILE2_HDR)
        val bigWithoutHdr = decoder(2160)
        assertFalse(Vp9Decoding.plays(hdr2160, listOf(small, bigWithoutHdr)))
        assertTrue(Vp9Decoding.plays(vp9(1080, "vp09.02.40.10.01.09.16.09.00"), listOf(small, bigWithoutHdr)))
    }

    @Test
    fun `a width or rate not told is taken as 16 by 9 at 30 frames`() {
        assertTrue(Vp9Decoding.plays(vp9(1080, "vp09.00.40.08"), listOf(decoder(1080, maxFps = 30.0))))
        assertFalse(Vp9Decoding.plays(vp9(1080, "vp09.00.40.08", fps = 60), listOf(decoder(1080, maxFps = 30.0))))
        assertFalse(Vp9Decoding.plays(vp9(1080, "vp09.00.40.08", width = 2560), listOf(decoder(1080))))
    }

    @Test
    fun `plain vp9 is SDR`() {
        assertTrue(Vp9Decoding.plays(vp9(2160, "vp9"), listOf(decoder(2160))))
    }
}
