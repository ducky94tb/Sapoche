package app.sapoche.core.tv

import kotlin.math.abs

/**
 * Tells the two arrivals of one Back press apart from two presses. With predictive back (Android 13 and later, on by
 * default for apps made for Android 16) one press of the remote's Back comes both as a key and through the back
 * callback, in an order that depends on the device: before the release, after it, or the callback first. Each press is
 * to be acted on once.
 */
class TvBackPairs(private val windowMs: Long = WINDOW_MS) {
    enum class Way { KEY, CALLBACK }

    /** The Back that was acted on and whose twin may still come the other way; null when there is none. */
    private var unpaired: Way? = null
    private var unpairedAtMs = 0L

    /**
     * Whether a Back that came [way] at [atMs] (one clock for both, such as uptime) is the twin of one already acted on
     * that came the other way, and so to be let go. When it is not, it is the one to act on, and its twin may follow. A
     * key's time is when it was pressed, which can be before a callback that came first was run: the gap counts either way.
     */
    fun isTwin(way: Way, atMs: Long): Boolean {
        val other = unpaired
        if (other != null && other != way && abs(atMs - unpairedAtMs) <= windowMs) {
            unpaired = null
            return true
        }
        unpaired = way
        unpairedAtMs = atMs
        return false
    }

    /** The press that came [way] is still going on at [atMs] (a key held, or let go): its twin may come after it. */
    fun held(way: Way, atMs: Long) {
        if (unpaired == way) unpairedAtMs = atMs
    }

    companion object {
        const val WINDOW_MS = 500L
    }
}
