package app.sapoche

import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.os.Build
import app.sapoche.core.VideoPicker
import app.sapoche.core.VideoSource
import app.sapoche.core.Vp9Decoder
import app.sapoche.core.Vp9Decoding

/**
 * What this phone plays of the picture of a song. H.264 up to 1080p is played by every phone in hardware. Above that
 * YouTube only has VP9, which is taken when the phone has a decoder for it that is hardware, and that takes the size
 * and the rate of the stream: VP9 decoded by the processor makes a phone hot (see `docs/systems/playback.md`). An HDR
 * stream (offered on a TV whose display shows HDR, never on a phone) also needs a decoder that lists VP9 Profile 2 HDR.
 */
object PictureDecoders {
    private const val VP9 = "video/x-vnd.on2.vp9"

    /** The hardware VP9 decoders of the phone: what the system lists is looked at once, as it takes a moment. */
    private val vp9: List<Vp9Decoder> by lazy {
        MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos
            .filter { !it.isEncoder && VP9 in it.supportedTypes && isHardware(it) }
            .mapNotNull { info ->
                val capabilities = info.getCapabilitiesForType(VP9)
                val video = capabilities.videoCapabilities ?: return@mapNotNull null
                Vp9Decoder(capabilities.profileLevels.orEmpty().map { it.profile }.toSet()) { width, height, fps ->
                    video.areSizeAndRateSupported(width, height, fps)
                }
            }
    }

    private fun isHardware(info: MediaCodecInfo): Boolean =
        if (Build.VERSION.SDK_INT >= 29) info.isHardwareAccelerated && !info.isSoftwareOnly
        else !info.name.startsWith("OMX.google.") && !info.name.startsWith("c2.android.") && !info.name.startsWith("c2.google.")

    /**
     * Whether the phone plays [source]: H.264 always, VP9 when a hardware decoder takes its size and rate (and, for HDR,
     * lists VP9 Profile 2 HDR: see [Vp9Decoding.plays]).
     */
    fun decodable(source: VideoSource): Boolean = when {
        source.format.equals("MPEG_4", ignoreCase = true) && source.codec.startsWith("avc1") -> true
        // YouTube writes the codec "vp9", or "vp09.00.40.08" with its profile and level
        source.format.equals("WEBM", ignoreCase = true) && (source.codec == "vp9" || source.codec.startsWith("vp09")) ->
            Vp9Decoding.plays(source, vp9)
        else -> false
    }

    /** The tallest picture this phone plays, at 30 frames per second; 1080 when it has no hardware VP9 decoder that takes more. */
    val maxHeight: Int by lazy {
        listOf(2160 to 3840, 1440 to 2560).firstOrNull { (height, width) -> vp9.any { it.takes(width, height, 30.0) } }?.first
            ?: VideoPicker.H264_MAX_HEIGHT
    }
}
