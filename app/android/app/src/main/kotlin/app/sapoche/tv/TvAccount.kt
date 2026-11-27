package app.sapoche.tv

import android.content.Context
import app.sapoche.EventLog
import app.sapoche.core.tv.OkHttpTvAuthTransport
import app.sapoche.core.tv.TvAuth
import app.sapoche.core.tv.TvDeviceCode
import app.sapoche.core.tv.TvPoll
import app.sapoche.core.tv.TvSignInWait
import app.sapoche.core.tv.TvTokenKeeper
import app.sapoche.core.tv.TvTokenStorage
import app.sapoche.core.tv.TvTokens
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/**
 * The TV's sign-in: asks for a code, waits for the person to approve it on another device, keeps the tokens (sealed, in
 * [TvAccountStore]) and gives them to [app.sapoche.core.tv.TvClient] through [keeper]. One sign-in at a time: a new
 * [start] or a [cancel] ends the wait in progress, which answers "cancelled". Called from the TV bridge on the main
 * thread; the work itself runs on IO. No token or device code leaves this class but to Google, and none is logged.
 */
class TvAccount(context: Context) {
    private val store = TvAccountStore(context.applicationContext)
    private val transport = OkHttpTvAuthTransport()
    private val auth = TvAuth(transport, transport::fetchPage, store.lastClient(), System::currentTimeMillis)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    /** The store, and the client pair saved beside every token saved, once it is known to work. */
    private val storage = object : TvTokenStorage {
        override fun load(): TvTokens? = store.load()

        override fun save(tokens: TvTokens?) {
            store.save(tokens)
            if (tokens != null) saveClient()
        }
    }

    /** What [app.sapoche.core.tv.TvClient] asks for its tokens. */
    val keeper = TvTokenKeeper(auth, storage, System::currentTimeMillis)

    private val starting = Mutex()

    /** The code of the last [start], until its wait ends. */
    @Volatile
    private var code: TvDeviceCode? = null

    @Volatile
    private var waiting: Deferred<String>? = null

    /** A new code to show; any wait in progress ends as "cancelled". */
    suspend fun start(): TvDeviceCode = starting.withLock {
        cancel()
        val fresh = withContext(Dispatchers.IO) { auth.deviceCode(store.deviceId()) }
        saveClient()
        code = fresh
        EventLog.d("tv", "sign-in: a code was given")
        fresh
    }

    /**
     * Polls for the code of the last [start] until "approved", "denied" or "expired" ("expired" too when there is none);
     * "cancelled" when [cancel] or a new [start] ended it. An approved sign-in is kept before the answer.
     */
    suspend fun await(): String {
        val wanted = code ?: return EXPIRED
        waiting?.cancel()
        val job = scope.async {
            val poll = TvSignInWait(auth, System::currentTimeMillis) {
                EventLog.d("tv", "sign-in: a poll failed (${it.javaClass.simpleName}); polling on")
            }.waitFor(wanted)
            when (poll) {
                is TvPoll.Approved -> {
                    keeper.signIn(poll.tokens)
                    APPROVED
                }
                TvPoll.Denied -> DENIED
                else -> EXPIRED
            }
        }
        waiting = job
        val answer = try {
            job.await()
        } catch (e: CancellationException) {
            // The caller itself was cancelled (the screen went away): nobody to answer
            currentCoroutineContext().ensureActive()
            CANCELLED
        } finally {
            if (waiting === job) waiting = null
        }
        if (answer != CANCELLED && code === wanted) code = null
        EventLog.k("tv", "sign-in: $answer")
        return answer
    }

    /** Ends a wait in progress (it answers "cancelled") and forgets its code. */
    fun cancel() {
        waiting?.cancel()
        waiting = null
        code = null
    }

    suspend fun signedIn(): Boolean = withContext(Dispatchers.IO) { keeper.isSignedIn() }

    /** Forgets the sign-in, after telling Google (best effort, a few seconds at most). */
    suspend fun signOut() {
        cancel()
        withContext(Dispatchers.IO) { keeper.signOut(scope) }
        EventLog.k("tv", "signed out")
    }

    private fun saveClient() {
        auth.lastCredentials?.let(store::saveClient)
    }

    private companion object {
        const val APPROVED = "approved"
        const val DENIED = "denied"
        const val EXPIRED = "expired"
        const val CANCELLED = "cancelled"
    }
}
