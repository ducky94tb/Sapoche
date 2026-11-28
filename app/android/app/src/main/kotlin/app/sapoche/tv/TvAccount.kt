package app.sapoche.tv

import android.content.Context
import app.sapoche.EventLog
import app.sapoche.core.tv.OkHttpTvAuthTransport
import app.sapoche.core.tv.TvAuth
import app.sapoche.core.tv.TvClientCredentials
import app.sapoche.core.tv.TvDeviceCode
import app.sapoche.core.tv.TvSignIn
import app.sapoche.core.tv.TvSignInAnswer
import app.sapoche.core.tv.TvTokenKeeper
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.withContext
import java.io.IOException

/**
 * The TV's sign-in: asks for a code, waits for the person to approve it on another device ([TvSignIn]), keeps the tokens
 * (sealed, in [TvAccountStore]) and gives them to [app.sapoche.core.tv.TvClient] through [keeper]. One sign-in at a time:
 * a new [start], a [cancel], a [signOut] or the waiting caller going away stops the poller, which then signs nobody in.
 * A sign-in reads the TV page for the client pair; the tokens' refreshes use the pair that issued them, saved beside
 * them, and never read the page. No token or device code leaves this class but to Google, and none is logged.
 */
class TvAccount(context: Context) {
    private val store = TvAccountStore(context.applicationContext)
    private val transport = OkHttpTvAuthTransport()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val now: () -> Long = System::currentTimeMillis

    private val signIn = TvSignIn(
        auth = TvAuth(transport, transport::fetchPage, store.lastClient(), now),
        scope = scope,
        now = now,
        onFailure = { EventLog.d("tv", "sign-in: a poll failed (${it.javaClass.simpleName}); polling on") },
    ) { tokens, client ->
        // On IO, in the poller. A new sign-in replaces whatever was kept, together with the pair that issued it
        store.save(null)
        store.saveTokenClient(client)
        keeper.signIn(tokens)
    }

    /** The auth for refreshes and revokes, built for the pair that issued the kept tokens; remade when that pair changes. */
    @Volatile
    private var refreshAuth: Pair<TvClientCredentials?, TvAuth>? = null

    private fun refreshAuth(): TvAuth {
        // The last good pair only for tokens kept before the pair was saved beside them
        val pair = store.tokenClient() ?: store.lastClient()
        refreshAuth?.let { (kept, auth) -> if (kept == pair) return auth }
        val auth = TvAuth(transport, { throw IOException("The TV page is not read for a refresh") }, pair, now)
        refreshAuth = pair to auth
        return auth
    }

    /** What [app.sapoche.core.tv.TvClient] asks for its tokens; a sign-out it reports is revoked in [scope]. */
    val keeper = TvTokenKeeper(::refreshAuth, store, scope, now)

    /** A new code to show; any wait in progress ends as "cancelled". */
    suspend fun start(): TvDeviceCode = withContext(Dispatchers.IO) {
        val code = signIn.start(store.deviceId())
        lastGoodClient()
        EventLog.d("tv", "sign-in: a code was given")
        code
    }

    /** "approved", "denied", "expired" (also when there is no code) or "cancelled"; an approval is kept before it. */
    suspend fun await(): String {
        val answer = signIn.await().name.lowercase()
        EventLog.k("tv", "sign-in: $answer")
        if (answer == "approved") lastGoodClient()
        return answer
    }

    /** Stops a wait in progress (it answers "cancelled") and forgets its code. */
    fun cancel() = signIn.cancel()

    suspend fun signedIn(): Boolean = withContext(Dispatchers.IO) { keeper.isSignedIn() }

    /** Stops any sign-in in progress, then forgets the sign-in after telling Google (best effort, a few seconds at most). */
    suspend fun signOut() {
        signIn.cancel()
        withContext(Dispatchers.IO) { keeper.signOut(scope) }
        EventLog.k("tv", "signed out")
    }

    /** The pair the sign-in settled on worked: kept for when the TV page cannot be read. */
    private fun lastGoodClient() {
        signIn.client()?.let(store::saveClient)
    }
}
