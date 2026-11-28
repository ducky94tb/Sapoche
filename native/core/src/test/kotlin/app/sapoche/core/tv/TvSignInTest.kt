package app.sapoche.core.tv

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import java.util.Collections
import java.util.concurrent.atomic.AtomicInteger
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class TvSignInTest {
    private val page = """clientId:"page-id",u:"page-secret""""
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    @AfterTest
    fun stop() = scope.cancel()

    /** Issues codes dev-1, dev-2, …; a poll for a code answers pending until the code is in [approvedCodes]. */
    private class Google : TvAuthTransport {
        private val issued = AtomicInteger()
        val polls = AtomicInteger()
        val approvedCodes: MutableSet<String> = Collections.synchronizedSet(mutableSetOf())

        override suspend fun post(url: String, body: String, contentType: String): Pair<Int, String> {
            if (url == TvAuth.DEVICE_CODE_URL) {
                val n = issued.incrementAndGet()
                return 200 to """{"device_code":"dev-$n","user_code":"USER-$n","expires_in":600,"interval":1}"""
            }
            polls.incrementAndGet()
            val approved = approvedCodes.any { "\"$it\"" in body }
            return if (approved) {
                200 to """{"access_token":"at","refresh_token":"rt","expires_in":3600}"""
            } else {
                400 to """{"error":"authorization_pending"}"""
            }
        }
    }

    private val signIns = Collections.synchronizedList(mutableListOf<Pair<TvTokens, TvClientCredentials?>>())

    private fun signIn(google: Google) = TvSignIn(
        auth = TvAuth(google, { page }, null) { 0L },
        scope = scope,
        now = { 0L },
        sleep = { delay(5) },
    ) { tokens, client -> signIns += tokens to client }

    /** Waits until [condition] holds, polling; fails the test after a second. */
    private suspend fun until(condition: () -> Boolean) = withTimeout(1_000) {
        while (!condition()) delay(5)
    }

    @Test
    fun `an approved code signs in with the client pair that issued it`() {
        runBlocking {
            val google = Google()
            val tv = signIn(google)
            assertEquals("USER-1", tv.start("device").userCode)
            google.approvedCodes += "dev-1"
            assertEquals(TvSignInAnswer.APPROVED, tv.await())
            assertEquals(TvClientCredentials("page-id", "page-secret"), signIns.single().second)
            assertEquals("rt", signIns.single().first.refreshToken)
            assertFalse(tv.isPolling())
        }
    }

    @Test
    fun `a caller cancelled mid-wait leaves no running poller, and a later approval of that code does not sign in`() {
        runBlocking {
            val google = Google()
            val tv = signIn(google)
            tv.start("device")
            val caller = launch(Dispatchers.Default) { tv.await() }
            until { google.polls.get() >= 2 }
            caller.cancelAndJoin()
            assertFalse(tv.isPolling())
            google.approvedCodes += "dev-1"
            val pollsAfter = google.polls.get()
            delay(100)
            assertTrue(google.polls.get() <= pollsAfter + 1, "the old code is still polled")
            assertTrue(signIns.isEmpty())
            // The old code is forgotten too: a new wait has nothing to wait for
            assertEquals(TvSignInAnswer.EXPIRED, tv.await())
        }
    }

    @Test
    fun `cancel ends the wait as cancelled, and a later approval does not sign in`() {
        runBlocking {
            val google = Google()
            val tv = signIn(google)
            tv.start("device")
            val waiting = async(Dispatchers.Default) { tv.await() }
            until { google.polls.get() >= 1 }
            tv.cancel()
            assertEquals(TvSignInAnswer.CANCELLED, waiting.await())
            assertFalse(tv.isPolling())
            google.approvedCodes += "dev-1"
            delay(100)
            assertTrue(signIns.isEmpty())
        }
    }

    @Test
    fun `a new start stops the old poller and only the new code can sign in`() {
        runBlocking {
            val google = Google()
            val tv = signIn(google)
            tv.start("device")
            val old = async(Dispatchers.Default) { tv.await() }
            until { google.polls.get() >= 1 }
            assertEquals("USER-2", tv.start("device").userCode)
            assertEquals(TvSignInAnswer.CANCELLED, old.await())
            google.approvedCodes += "dev-1"
            delay(100)
            assertTrue(signIns.isEmpty())
            google.approvedCodes += "dev-2"
            assertEquals(TvSignInAnswer.APPROVED, tv.await())
            assertEquals(1, signIns.size)
        }
    }

    @Test
    fun `a second wait on the same code stops the first`() {
        runBlocking {
            val google = Google()
            val tv = signIn(google)
            tv.start("device")
            val first = async(Dispatchers.Default) { tv.await() }
            until { google.polls.get() >= 1 }
            val second = async(Dispatchers.Default) { tv.await() }
            assertEquals(TvSignInAnswer.CANCELLED, first.await())
            google.approvedCodes += "dev-1"
            assertEquals(TvSignInAnswer.APPROVED, second.await())
            assertEquals(1, signIns.size)
        }
    }

    @Test
    fun `waiting with no code answers expired`() {
        runBlocking {
            val google = Google()
            assertEquals(TvSignInAnswer.EXPIRED, signIn(google).await())
            assertEquals(0, google.polls.get())
        }
    }
}
