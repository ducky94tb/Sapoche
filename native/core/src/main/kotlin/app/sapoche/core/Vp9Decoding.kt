package app.sapoche.core

/**
 * A hardware VP9 decoder as the system lists it: the profiles it names (the `profile` of its
 * `MediaCodecInfo.CodecProfileLevel`s), and whether it takes a picture of a width and height at a rate.
 */
class Vp9Decoder(val profiles: Set<Int>, val takes: (width: Int, height: Int, fps: Double) -> Boolean)

/** Which VP9 streams a device's hardware decoders play. */
object Vp9Decoding {
    /** `MediaCodecInfo.CodecProfileLevel.VP9Profile2HDR`: VP9 Profile 2 (10 bits) with HDR. */
    const val PROFILE2_HDR = 0x1000

    /** `MediaCodecInfo.CodecProfileLevel.VP9Profile2HDR10Plus`. */
    const val PROFILE2_HDR10_PLUS = 0x4000

    /**
     * Whether one of [decoders] plays [source]: one that takes its size and rate (a width not told is taken as 16:9, a
     * rate as 30 frames) and, for an HDR stream (VP9 Profile 2, 10 bits), that also lists a Profile 2 HDR profile. That
     * the display shows HDR says nothing of the decoder: a TV can list HDR and still decode 8 bits only.
     */
    fun plays(source: VideoSource, decoders: List<Vp9Decoder>): Boolean {
        val width = if (source.width > 0) source.width else source.height * 16 / 9
        val rate = if (source.fps > 0) source.fps else 30
        val hdr = VideoPicker.isHdr(source.codec)
        return decoders.any { decoder ->
            (!hdr || decoder.profiles.any { it == PROFILE2_HDR || it == PROFILE2_HDR10_PLUS }) &&
                decoder.takes(width, source.height, rate.toDouble())
        }
    }
}
