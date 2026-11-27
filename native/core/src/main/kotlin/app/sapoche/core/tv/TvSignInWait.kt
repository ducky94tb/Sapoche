package app.sapoche.core.tv

import kotlinx.coroutines.delay
import java.io.IOException

/**
 * Polls for a device code until the person approves or denies it on another device, or it expires. YouTube's slow_down
 * raises the interval for the polls after it. A poll that fails with an [IOException] (no network, an odd answer) is
 * handed to [onFailure] and polling goes on at the same interval until the code's expiry; the exception's message is
 * never needed, so a caller logs its kind alone.
 */
class TvSignInWait(
    private val auth: TvAuth,
    private val now: () -> Long,
    private val sleep: suspend (Long) -> Unit = { delay(it) },
    private val onFailure: (IOException) -> Unit = {},
) {
    /** [TvPoll.Approved], [TvPoll.Denied] or [TvPoll.Expired]; cancelling the caller stops it. */
    suspend fun waitFor(code: TvDeviceCode): TvPoll {
        val deadline = now() + code.expiresInSec * 1000L
        var current = code
        while (true) {
            val intervalMs = current.intervalSec.coerceAtLeast(1) * 1000L
            if (now() + intervalMs > deadline) return TvPoll.Expired
            sleep(intervalMs)
            val answer = try {
                auth.poll(current)
            } catch (e: IOException) {
                onFailure(e)
                continue
            }
            when (answer) {
                TvPoll.Pending -> Unit
                is TvPoll.SlowDown -> current = current.copy(intervalSec = answer.intervalSec)
                else -> return answer
            }
        }
    }
}
