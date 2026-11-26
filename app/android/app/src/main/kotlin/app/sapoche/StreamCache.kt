package app.sapoche

import app.sapoche.core.AudioPicker
import app.sapoche.core.AudioQuality
import app.sapoche.core.AudioSource
import app.sapoche.core.CaptionTrack
import app.sapoche.core.InnertubePlayer
import app.sapoche.core.Probe
import app.sapoche.core.ProbeResult
import app.sapoche.core.Resolved
import app.sapoche.core.StreamResolver
import app.sapoche.core.VideoPicker
import app.sapoche.core.VideoManifest
import app.sapoche.core.VideoSource
import app.sapoche.sync.LoadFailure
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.schabi.newpipe.extractor.exceptions.ContentNotAvailableException
import org.schabi.newpipe.extractor.exceptions.ContentNotSupportedException
import java.io.IOException
import java.io.InterruptedIOException
import java.net.ConnectException
import java.net.NoRouteToHostException
import java.net.UnknownHostException
import java.util.concurrent.ConcurrentHashMap
import kotlin.random.Random

/**
 * Resolves video ids to playable stream URLs, validates them, and caches them.
 *
 * Some URLs handed out by YouTube are silently broken: the first bytes download but
 * the middle of the file returns 403. Each fresh URL is therefore probed and re-resolved
 * a few times before we give it to the player.
 *
 * All methods block; they are meant to run on the player's loader thread. A resolve itself runs apart from the thread
 * that asked for it and is shared by everyone who wants the same video, so a load the player gives up on (another song
 * was tapped) does not throw away a resolve that the next load of that song can use.
 */
class StreamCache(
    private val resolver: StreamResolver,
    private val probe: Probe,
) {
    private data class Entry(
        val best: AudioSource,
        val audio: List<AudioSource>,
        val videos: List<VideoSource>,
        val resolvedAtMs: Long,
        val durationMs: Long = 0,
        val captions: List<CaptionTrack> = emptyList(),
    ) {
        val url get() = best.url
    }

    /** An audio stream to read a song from: its address, which stream it is, and whether the pinned one was followed. */
    data class AudioPick(val url: String, val itag: Int, val honoursPin: Boolean, val loudnessDb: Double? = null)
    private data class VideoEntry(val url: String, val resolvedAtMs: Long)

    private val entries = ConcurrentHashMap<String, Entry>()
    private val videoEntries = ConcurrentHashMap<String, VideoEntry>()
    private val locks = ConcurrentHashMap<String, Any>()
    private val resolving = ConcurrentHashMap<String, Deferred<Entry>>()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    /** Returns a validated stream URL for [videoId], resolving if needed. */
    fun get(videoId: String): String = getAudio(videoId, null).url

    /** Already-resolved audio stream of [videoId] (matching [itag] when given), without doing any network I/O. */
    fun cachedAudio(videoId: String, itag: Int?): AudioSource? {
        val entry = entries[videoId] ?: return null
        return if (itag != null) entry.audio.firstOrNull { it.itag == itag } ?: entry.best else entry.best
    }

    /**
     * Returns a validated audio stream for [videoId], resolving if needed. With [pinnedItag] (the stream the bytes
     * kept on disk belong to) that stream is used as long as the video offers it and it works; see [AudioPicker].
     * Without one, [quality] decides which stream.
     */
    fun getAudio(videoId: String, pinnedItag: Int?, quality: AudioQuality = AudioQuality.MAX): AudioPick {
        val entry = entry(videoId)
        val pick = AudioPicker.pick(entry.audio, pinnedItag, quality) ?: throw IOException("$videoId has no audio stream")
        // The best stream was probed when it was resolved; another one has not been looked at yet
        if (pick.source.itag == entry.best.itag) return AudioPick(pick.source.url, pick.source.itag, pick.honoursPin, pick.source.loudnessDb)
        val probed = runBlocking { probe.check(pick.source) }
        EventLog.d("resolve", "$videoId pinned itag=${pick.source.itag} probe=${probed.headStatus}/${probed.midStatus}/${probed.tailStatus}")
        return if (probed.ok) {
            AudioPick(pick.source.url, pick.source.itag, pick.honoursPin, pick.source.loudnessDb)
        } else {
            AudioPick(entry.best.url, entry.best.itag, false, entry.best.loudnessDb)
        }
    }

    /**
     * Returns the manifest of the picture of [videoId] (see [VideoManifest]): every stream this phone [decodable] plays,
     * so that the player can move between them while the song goes on. Before it is given out the stream the player
     * will start with, the one [VideoPicker] picks for [maxHeight] and [budgetKbps], is probed like the sound is. It
     * comes from the same resolve as the audio. The address of a stream is kept by the stream it is of, not by the
     * limits that picked it, as those change with the network from one song to the next.
     */
    fun videoManifest(videoId: String, maxHeight: Int, budgetKbps: Long, decodable: (VideoSource) -> Boolean, hdr: Boolean = false): String {
        synchronized(locks.getOrPut(videoId) { Any() }) {
            var lastProblem = "unknown"
            for (attempt in 1..MAX_ATTEMPTS) {
                val entry = entry(videoId)
                val playable = VideoPicker.playable(entry.videos, hdr, decodable)
                val pick = VideoPicker.pick(playable, VideoPicker.startCeiling(maxHeight, budgetKbps), budgetKbps, hdr = hdr)
                    ?: throw IOException("$videoId has no video stream")
                val key = "$videoId#${pick.itag}"
                if (videoEntries[key]?.let { System.currentTimeMillis() - it.resolvedAtMs < MAX_AGE_MS } != true) {
                    val probed = runBlocking { probe.check(pick.url, pick.contentLength) }
                    EventLog.d(
                        "resolve",
                        "$videoId video attempt=$attempt itag=${pick.itag} ${pick.height}p ${pick.format} ${pick.codec} " +
                            "${pick.bitrateKbps}kbps (up to ${maxHeight}p, budget ${budgetKbps}kbps, ${playable.size} streams) " +
                            "probe=${probed.headStatus}/${probed.midStatus}/${probed.tailStatus} " +
                            if (probed.ok) "OK" else "POISONED",
                    )
                    if (!probed.ok) {
                        lastProblem = "probe ${probed.headStatus}/${probed.midStatus}/${probed.tailStatus}"
                        entries.remove(videoId) // the next round resolves again
                        continue
                    }
                    videoEntries[key] = VideoEntry(pick.url, System.currentTimeMillis())
                }
                return VideoManifest.dash(playable, entry.durationMs) { videoAddress(videoId, it.itag) }
                    ?: throw IOException("$videoId has no picture stream that tells where its segments are")
            }
            throw IOException("Could not get a working video stream for $videoId after $MAX_ATTEMPTS attempts ($lastProblem)")
        }
    }

    /** The picture streams of [videoId], from the same resolve as the rest of its addresses; resolves when none is kept. */
    fun videos(videoId: String): List<VideoSource> = entry(videoId).videos

    /**
     * The subtitle tracks of [videoId]. Their addresses are signed and do not last, so they are taken from the resolve the
     * streams are read from now, resolving again when it is too old, and only right before the player reads them.
     */
    fun captions(videoId: String): List<CaptionTrack> = entry(videoId).captions

    /** The address a stream of the manifest is read from, which [videoUrl] turns into the real one when it is opened. */
    fun videoAddress(videoId: String, itag: Int) = "${SapocheMediaSourceFactory.VIDEO_SCHEME}:$videoId/$itag"

    /** The real address of the picture stream [itag] of [videoId], from the resolve the manifest came from. */
    fun videoUrl(videoId: String, itag: Int): String =
        entry(videoId).videos.firstOrNull { it.itag == itag }?.url ?: throw IOException("$videoId has no picture stream $itag")

    private val warmLock = Any()
    private var warmQueue: List<String> = emptyList()
    private var warming = false

    /**
     * Resolves [videoIds] in the background, one at a time and in order, as a touch on the first of them is the likely
     * next step: the touch then waits for the resolve that is running instead of starting its own, or finds the streams
     * kept. One at a time because a lookup that runs beside others takes several times as long (nine at once took 6 to 9
     * seconds each, against 2 to 4 alone). A newer list replaces what has not been started; a failure is only forgotten,
     * and the touch tries again.
     */
    fun warm(videoIds: List<String>) {
        synchronized(warmLock) {
            warmQueue = videoIds
            if (warming) return
            warming = true
        }
        scope.launch {
            try {
                while (true) {
                    val next = synchronized(warmLock) {
                        warmQueue.firstOrNull().also { warmQueue = warmQueue.drop(1) }
                    } ?: break
                    if (entries[next]?.let(::isFresh) == true) continue
                    try {
                        shared(next).also { it.start() }.await()
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        EventLog.d("resolve", "$next warm-up failed: ${e.javaClass.simpleName}")
                    }
                }
            } finally {
                synchronized(warmLock) { warming = false }
            }
        }
    }

    /** Drops the cached URLs so the next [get] resolves again. */
    fun invalidate(videoId: String) {
        entries.remove(videoId)
        videoEntries.keys.removeIf { it.startsWith("$videoId#") }
    }

    /**
     * The kept streams of [videoId], or those of a resolve: the one already running for it if there is one (preload,
     * or a load the player gave up on), else a new one. Waiting stops when the player cancels the load, the resolve
     * carries on.
     */
    private fun entry(videoId: String): Entry {
        entries[videoId]?.takeIf { isFresh(it) }?.let { return it }
        val shared = shared(videoId)
        shared.start()
        return try {
            runBlocking { shared.await() }
        } catch (e: InterruptedException) {
            throw InterruptedIOException("Waiting for $videoId was cancelled")
        } catch (e: CancellationException) {
            throw InterruptedIOException("Waiting for $videoId was cancelled")
        }
    }

    /** The resolve of [videoId] that is running, or a new one, not started yet. */
    private fun shared(videoId: String): Deferred<Entry> = resolving.computeIfAbsent(videoId) { id ->
        // Started only once it is in the map, so that finishing at once cannot leave it there
        scope.async(start = CoroutineStart.LAZY) { resolveValidated(id) }
            .also { resolve -> resolve.invokeOnCompletion { resolving.remove(id, resolve) } }
    }

    private suspend fun resolveValidated(videoId: String): Entry {
        var lastProblem = "unknown"
        var lastError: Exception? = null
        for (attempt in 1..MAX_ATTEMPTS) {
            var waited = false
            try {
                val resolved = resolver.resolve(videoId)
                val entry = Entry(resolved.best, resolved.all, resolved.videos, System.currentTimeMillis(), resolved.track.durationSec * 1000L, resolved.captions)
                if (resolved.via == InnertubePlayer.VIA) {
                    // The addresses of the app API have not been seen to break, so the song starts at once and the probe runs
                    // beside it; if it finds the address broken, the address is dropped and the player's own retry (see
                    // [PatientLoadErrorPolicy]) fetches a new one when the break is reached
                    entries[videoId] = entry
                    scope.launch { verify(videoId, entry, resolved, attempt) }
                    return entry
                }
                val probed = probe.check(resolved.best)
                logResolve(videoId, attempt, resolved, probed)
                if (probed.ok) return entry.also { entries[videoId] = it }
                lastProblem = "probe ${probed.headStatus}/${probed.midStatus}/${probed.tailStatus}"
                lastError = null
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                lastProblem = "${e.javaClass.simpleName}: ${e.message?.lineSequence()?.firstOrNull()}"
                lastError = e
                EventLog.d("resolve", "$videoId attempt=$attempt failed: $lastProblem")
                // Removed, private, blocked in this country, age restricted, live: no try will play it
                if (e is ContentNotAvailableException || e is ContentNotSupportedException) {
                    throw LoadFailure(LoadFailure.Reason.UNPLAYABLE, "$videoId cannot be played ($lastProblem)", e)
                }
                // Without a network every try fails at once: a network that is only changing gets a moment
                if (isOffline(e) && attempt < MAX_ATTEMPTS) {
                    delay(OFFLINE_RETRY_MS)
                    waited = true
                }
            }
            // A hiccup of YouTube's (a limit on how often, a network that flickered) is over in a moment: three tries in the
            // same second would all be lost to it. Each try waits a little longer than the one before
            if (!waited && attempt < MAX_ATTEMPTS) delay(retryDelayMs(attempt))
        }
        if (isOffline(lastError)) throw LoadFailure(LoadFailure.Reason.OFFLINE, "No network to get $videoId ($lastProblem)", lastError)
        throw ResolveFailed("Could not get a working stream for $videoId after $MAX_ATTEMPTS attempts ($lastProblem)")
    }

    /** The probe of an address that is already in use; a broken one is forgotten, unless something newer took its place. */
    private suspend fun verify(videoId: String, entry: Entry, resolved: Resolved, attempt: Int) {
        val probed = try {
            probe.check(resolved.best)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // Not being able to look says nothing about the address
            EventLog.d("resolve", "$videoId probe failed: ${e.javaClass.simpleName}")
            return
        }
        logResolve(videoId, attempt, resolved, probed)
        if (!probed.ok) entries.remove(videoId, entry)
    }

    private fun logResolve(videoId: String, attempt: Int, resolved: Resolved, probed: ProbeResult) = EventLog.d(
        "resolve",
        "$videoId attempt=$attempt via=${resolved.via} resolve=${resolved.resolveMs}ms${resolved.steps.let { if (it.isEmpty()) "" else " ($it)" }} " +
            "itag=${resolved.best.itag} ${resolved.best.codec} ${resolved.best.bitrateKbps}kbps " +
            "probe=${probed.headStatus}/${probed.midStatus}/${probed.tailStatus} " +
            "firstByte=${probed.firstByteMs}ms ${if (probed.ok) "OK" else "POISONED"}",
    )

    /** The tries to get a working stream were all used up; the player does not try again by itself, see [PatientLoadErrorPolicy]. */
    class ResolveFailed(message: String) : IOException(message)

    /** YouTube could not even be reached: no network, or none that goes anywhere. */
    private fun isOffline(error: Throwable?) = generateSequence(error) { it.cause }.take(8)
        .any { it is UnknownHostException || it is ConnectException || it is NoRouteToHostException }

    // Stream URLs expire after about 6 hours; stay well inside that
    private fun isFresh(entry: Entry) = System.currentTimeMillis() - entry.resolvedAtMs < MAX_AGE_MS

    private companion object {
        const val MAX_ATTEMPTS = 3
        const val MAX_AGE_MS = 4 * 60 * 60 * 1000L
        const val OFFLINE_RETRY_MS = 500L

        /** How long to wait after the [attempt]th try that failed, and a little more at random so that tries do not move in step. */
        fun retryDelayMs(attempt: Int, random: Random = Random.Default): Long = RETRY_DELAYS_MS[(attempt - 1).coerceIn(0, RETRY_DELAYS_MS.lastIndex)] + random.nextLong(0, 300)

        private val RETRY_DELAYS_MS = longArrayOf(800, 2_000)
    }
}
