package app.sapoche.core.tv

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.async
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull

/** Where the signed-in person's tokens are kept between runs; null is "nobody signed in". It never logs them. */
interface TvTokenStorage {
    fun load(): TvTokens?

    fun save(tokens: TvTokens?)
}

/**
 * Holds the signed-in person's tokens for [TvClient]. An access token within [EARLY_MS] of its expiry is refreshed before it
 * is answered; one refresh at a time, so callers that need one together share it. A refused refresh token ([TvSignedOut])
 * forgets the sign-in; a network failure propagates and keeps it. No token is ever put in a message, log or exception.
 *
 * [auth] is asked for at each refresh and revoke: a refresh must use the client pair that issued the tokens, which the
 * caller keeps beside them (see TvAccount on Android), not whatever pair the TV page shows today.
 */
class TvTokenKeeper(
    private val auth: () -> TvAuth,
    private val storage: TvTokenStorage,
    private val now: () -> Long,
) : TvSession {
    constructor(auth: TvAuth, storage: TvTokenStorage, now: () -> Long) : this({ auth }, storage, now)

    /** One refresh at a time. */
    private val lock = Mutex()

    /** Guards the fields below; held only for short, non-suspending work. */
    private val state = Any()
    private var tokens: TvTokens? = null
    private var loaded = false

    /** Bumped by every sign-in and sign-out, so a refresh that began before one does not write over it. */
    private var generation = 0
    private var refreshedAtMs: Long? = null

    /** The tokens (read from storage the first time) and the generation they belong to. */
    private fun snapshot(): Pair<TvTokens?, Int> = synchronized(state) {
        if (!loaded) {
            tokens = storage.load()
            loaded = true
        }
        tokens to generation
    }

    override suspend fun accessToken(): String? {
        val (seen, _) = snapshot()
        if (seen == null) return null
        if (seen.expiresAtMs - now() > EARLY_MS) return seen.accessToken
        return lock.withLock {
            // Another caller may have refreshed while this one waited for the lock
            val (t, gen) = snapshot()
            when {
                t == null -> null
                t.expiresAtMs - now() > EARLY_MS -> t.accessToken
                else -> refresh(t, gen)
            }
        }
    }

    override suspend fun refreshed(): String? {
        val (seen, _) = snapshot()
        if (seen == null) return null
        return lock.withLock {
            val (t, gen) = snapshot()
            when {
                t == null -> null
                // Another caller refreshed since this one was refused, or a moment ago: that token is the new one
                t !== seen || justRefreshed() -> t.accessToken
                else -> refresh(t, gen)
            }
        }
    }

    override fun signedOut() {
        clear()
    }

    /** Whether someone is signed in on this TV. */
    fun isSignedIn(): Boolean = snapshot().first != null

    /** Keeps the tokens a sign-in was approved with, in place of any before. */
    fun signIn(fresh: TvTokens) {
        synchronized(state) {
            generation++
            tokens = fresh
            loaded = true
            refreshedAtMs = now()
            storage.save(fresh)
        }
    }

    /**
     * Revokes the refresh token, best effort, then forgets the sign-in. The revoke runs in [scope] and is waited for
     * [waitMs] at most: a slow or failed one never keeps the sign-out from happening at once.
     */
    suspend fun signOut(scope: CoroutineScope, waitMs: Long = REVOKE_WAIT_MS) {
        val refreshToken = snapshot().first?.refreshToken
        if (refreshToken != null) {
            val revoking = scope.async {
                try {
                    auth().revoke(refreshToken)
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Exception) {
                    // Best effort: the tokens are forgotten here either way
                }
            }
            withTimeoutOrNull(waitMs) { revoking.await() }
        }
        clear()
    }

    /** Must hold [lock]. Answers the new access token, or null when the refresh token was refused. */
    private suspend fun refresh(t: TvTokens, gen: Int): String? {
        val fresh = try {
            auth().refresh(t.refreshToken)
        } catch (_: TvSignedOut) {
            synchronized(state) { if (generation == gen) clear() }
            return null
        }
        return synchronized(state) {
            if (generation == gen) {
                tokens = fresh
                refreshedAtMs = now()
                storage.save(fresh)
            }
            tokens?.accessToken
        }
    }

    private fun justRefreshed(): Boolean = synchronized(state) {
        val at = refreshedAtMs
        at != null && now() - at < JUST_REFRESHED_MS
    }

    private fun clear() {
        synchronized(state) {
            generation++
            tokens = null
            loaded = true
            refreshedAtMs = null
            storage.save(null)
        }
    }

    companion object {
        /** An access token this close to its expiry is refreshed before it is used. */
        const val EARLY_MS = 60_000L

        /** A refresh this recent answers a caller's 401 instead of another refresh. */
        const val JUST_REFRESHED_MS = 10_000L

        /** How long a sign-out waits for the revoke before it forgets the tokens anyway. */
        const val REVOKE_WAIT_MS = 3_000L
    }
}
