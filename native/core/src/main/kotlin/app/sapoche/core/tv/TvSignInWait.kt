package app.sapoche.core.tv

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.async
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.isActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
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

/** How a wait for a sign-in ended; the channel to Dart sends [name] in lower case. */
enum class TvSignInAnswer { APPROVED, DENIED, EXPIRED, CANCELLED }

/**
 * One sign-in at a time: [start] asks for a code, [await] polls it in [scope] (see [TvSignInWait]) and hands an approval to
 * [approved] with the client pair that issued the code. The poller never outlives its wait: a new [start], [cancel], a
 * second [await], or the waiting caller being cancelled stops it, and a stopped poller can no longer sign in (the approval
 * and [cancel] exclude each other). Holds no token: they go straight to [approved].
 */
class TvSignIn(
    private val auth: TvAuth,
    private val scope: CoroutineScope,
    private val now: () -> Long,
    private val sleep: suspend (Long) -> Unit = { delay(it) },
    private val onFailure: (IOException) -> Unit = {},
    private val approved: (TvTokens, TvClientCredentials?) -> Unit,
) {
    private val starting = Mutex()

    /** Guards [code] and [poller]; also held while an approval is handed over, so [cancel] cannot cross it. */
    private val state = Any()
    private var code: TvDeviceCode? = null
    private var poller: Deferred<TvSignInAnswer>? = null

    /** A new code to show; a wait in progress ends as [TvSignInAnswer.CANCELLED]. */
    suspend fun start(deviceId: String): TvDeviceCode = starting.withLock {
        cancel()
        val fresh = auth.deviceCode(deviceId)
        synchronized(state) { code = fresh }
        fresh
    }

    /** Polls the code of the last [start]; [TvSignInAnswer.EXPIRED] when there is none. */
    suspend fun await(): TvSignInAnswer {
        val (wanted, job) = synchronized(state) {
            val wanted = code ?: return TvSignInAnswer.EXPIRED
            poller?.cancel()
            val job = scope.async { poll(wanted) }
            poller = job
            wanted to job
        }
        return try {
            job.await().also { forget(wanted, job) }
        } catch (e: CancellationException) {
            // Stopped by start, cancel or a second await (the code is theirs to keep or forget), or the caller went away
            synchronized(state) { job.cancel() }
            if (!currentCoroutineContext().isActive) {
                // Nobody is waiting any more: the poller and its code go with the caller
                forget(wanted, job)
                throw e
            }
            TvSignInAnswer.CANCELLED
        } catch (e: Exception) {
            forget(wanted, job)
            throw e
        }
    }

    /** Stops a wait in progress (it answers [TvSignInAnswer.CANCELLED]) and forgets its code. */
    fun cancel() {
        synchronized(state) {
            poller?.cancel()
            code = null
        }
    }

    /** The client pair the sign-in settled on (see [TvAuth.credentials]), once a code was asked for. */
    fun client(): TvClientCredentials? = auth.lastCredentials

    /** Whether a poller is still running; for tests. */
    fun isPolling(): Boolean = synchronized(state) { poller?.isActive == true }

    private suspend fun CoroutineScope.poll(wanted: TvDeviceCode): TvSignInAnswer {
        val poll = TvSignInWait(auth, now, sleep, onFailure).waitFor(wanted)
        return synchronized(state) {
            // A cancel that came first wins: this poller signs nobody in
            ensureActive()
            when (poll) {
                is TvPoll.Approved -> {
                    approved(poll.tokens, auth.lastCredentials)
                    TvSignInAnswer.APPROVED
                }
                TvPoll.Denied -> TvSignInAnswer.DENIED
                else -> TvSignInAnswer.EXPIRED
            }
        }
    }

    private fun forget(wanted: TvDeviceCode, job: Deferred<TvSignInAnswer>) {
        synchronized(state) {
            if (code === wanted) code = null
            if (poller === job) poller = null
        }
    }
}
