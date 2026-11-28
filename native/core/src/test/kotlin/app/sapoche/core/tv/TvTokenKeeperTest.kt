package app.sapoche.core.tv

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.cancel
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.yield
import java.io.IOException
import java.util.concurrent.atomic.AtomicInteger
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertTrue

class TvTokenKeeperTest {
    private val page = """clientId:"test-id",u:"test-secret""""

    private class Storage(var saved: TvTokens? = null) : TvTokenStorage {
        var loads = 0
        val writes = mutableListOf<TvTokens?>()
        override fun load(): TvTokens? {
            loads++
            return saved
        }

        override fun save(tokens: TvTokens?) {
            writes += tokens
            saved = tokens
        }
    }

    /**
     * Answers the token URL with [refreshAnswer] (status to body); when [gate] is set, every refresh waits for it first, so
     * that callers really overlap. The revoke URL waits for [revokeGate] when it is set.
     */
    private class Transport(var refreshAnswer: Pair<Int, String> = 200 to """{"access_token":"new-at","expires_in":3600}""") : TvAuthTransport {
        val refreshes = AtomicInteger()
        val revokes = AtomicInteger()
        var gate: CompletableDeferred<Unit>? = null
        var revokeGate: CompletableDeferred<Unit>? = null
        var failWith: IOException? = null
        val started = CompletableDeferred<Unit>()
        val revokeStarted = CompletableDeferred<Unit>()

        override suspend fun post(url: String, body: String, contentType: String): Pair<Int, String> {
            if (url == TvAuth.REVOKE_URL) {
                revokes.incrementAndGet()
                revokeStarted.complete(Unit)
                revokeGate?.await()
                return 200 to "{}"
            }
            refreshes.incrementAndGet()
            started.complete(Unit)
            gate?.await()
            failWith?.let { throw it }
            return refreshAnswer
        }
    }

    private var clock = 1_000_000L

    /** Where a keeper revokes the tokens of a sign-out it was told of ([TvTokenKeeper.signedOut]). */
    private val background = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    @AfterTest
    fun stopBackground() = background.cancel()

    private fun keeper(transport: Transport, storage: Storage) =
        TvTokenKeeper({ TvAuth(transport, { page }, null) { clock } }, storage, background) { clock }

    private fun tokens(expiresInMs: Long) = TvTokens("old-at", "old-rt", clock + expiresInMs)

    @Test
    fun `two callers needing a refresh at once make one refresh`() {
        runBlocking(Dispatchers.Default) {
            val transport = Transport().apply { gate = CompletableDeferred() }
            val storage = Storage(tokens(expiresInMs = 30_000))
            val keeper = keeper(transport, storage)
            val first = async { keeper.accessToken() }
            transport.started.await()
            val second = async { keeper.accessToken() }
            // The second caller is waiting on the lock while the first one's refresh is held open
            repeat(10) { yield() }
            transport.gate!!.complete(Unit)
            val answers = listOf(first, second).awaitAll()
            assertEquals(listOf("new-at", "new-at"), answers)
            assertEquals(1, transport.refreshes.get())
            assertEquals("new-at", storage.saved?.accessToken)
            assertEquals("old-rt", storage.saved?.refreshToken)
        }
    }

    @Test
    fun `two refreshed calls at once make one refresh`() {
        runBlocking(Dispatchers.Default) {
            val transport = Transport().apply { gate = CompletableDeferred() }
            val keeper = keeper(transport, Storage(tokens(expiresInMs = 3_600_000)))
            val first = async { keeper.refreshed() }
            transport.started.await()
            val second = async { keeper.refreshed() }
            repeat(10) { yield() }
            transport.gate!!.complete(Unit)
            assertEquals(listOf("new-at", "new-at"), listOf(first, second).awaitAll())
            assertEquals(1, transport.refreshes.get())
        }
    }

    @Test
    fun `a token far from its expiry is answered without a refresh`() {
        runBlocking {
            val transport = Transport()
            val storage = Storage(tokens(expiresInMs = 61_000))
            val keeper = keeper(transport, storage)
            assertEquals("old-at", keeper.accessToken())
            assertEquals("old-at", keeper.accessToken())
            assertEquals(0, transport.refreshes.get())
            // Read from storage once, then kept
            assertEquals(1, storage.loads)
        }
    }

    @Test
    fun `a token within 60 seconds of its expiry is refreshed first and saved`() {
        runBlocking {
            val transport = Transport()
            val storage = Storage(tokens(expiresInMs = 60_000))
            val keeper = keeper(transport, storage)
            assertEquals("new-at", keeper.accessToken())
            assertEquals(1, transport.refreshes.get())
            assertEquals(TvTokens("new-at", "old-rt", clock + 3_600_000), storage.saved)
            assertEquals("new-at", keeper.accessToken())
            assertEquals(1, transport.refreshes.get())
        }
    }

    @Test
    fun `nobody signed in answers null and asks nothing`() {
        runBlocking {
            val transport = Transport()
            val keeper = keeper(transport, Storage(null))
            assertNull(keeper.accessToken())
            assertNull(keeper.refreshed())
            assertEquals(0, transport.refreshes.get())
            assertEquals(false, keeper.isSignedIn())
        }
    }

    @Test
    fun `a refused refresh token signs out and clears storage`() {
        runBlocking {
            val transport = Transport(400 to """{"error":"invalid_grant"}""")
            val storage = Storage(tokens(expiresInMs = 10_000))
            val keeper = keeper(transport, storage)
            assertNull(keeper.accessToken())
            assertNull(storage.saved)
            assertEquals(listOf<TvTokens?>(null), storage.writes)
            assertNull(keeper.accessToken())
            assertEquals(1, transport.refreshes.get())
            assertEquals(false, keeper.isSignedIn())
        }
    }

    @Test
    fun `a network failure during a refresh propagates and keeps the tokens`() {
        runBlocking {
            val transport = Transport().apply { failWith = IOException("offline") }
            val storage = Storage(tokens(expiresInMs = 10_000))
            val keeper = keeper(transport, storage)
            assertFailsWith<IOException> { keeper.accessToken() }
            assertFailsWith<IOException> { keeper.refreshed() }
            assertTrue(storage.writes.isEmpty())
            assertEquals("old-rt", storage.saved?.refreshToken)
            assertEquals(true, keeper.isSignedIn())
            transport.failWith = null
            assertEquals("new-at", keeper.accessToken())
        }
    }

    @Test
    fun `refreshed refreshes a token that is not near its expiry, but not twice in a row`() {
        runBlocking {
            val transport = Transport()
            val keeper = keeper(transport, Storage(tokens(expiresInMs = 3_600_000)))
            assertEquals("new-at", keeper.refreshed())
            assertEquals(1, transport.refreshes.get())
            // Another caller's 401 right after: the token was just refreshed, so it is answered as it is
            clock += 1_000
            assertEquals("new-at", keeper.refreshed())
            assertEquals(1, transport.refreshes.get())
            clock += 60_000
            assertEquals("new-at", keeper.refreshed())
            assertEquals(2, transport.refreshes.get())
        }
    }

    @Test
    fun `signedOut clears the storage and the tokens`() {
        runBlocking {
            val transport = Transport()
            val storage = Storage(tokens(expiresInMs = 3_600_000))
            val keeper = keeper(transport, storage)
            assertEquals("old-at", keeper.accessToken())
            keeper.signedOut()
            assertNull(storage.saved)
            assertNull(keeper.accessToken())
            assertEquals(false, keeper.isSignedIn())
        }
    }

    @Test
    fun `a sign-in is saved and answered`() {
        runBlocking {
            val transport = Transport()
            val storage = Storage(null)
            val keeper = keeper(transport, storage)
            keeper.signIn(TvTokens("at", "rt", clock + 3_600_000))
            assertEquals("rt", storage.saved?.refreshToken)
            assertEquals("at", keeper.accessToken())
            assertEquals(true, keeper.isSignedIn())
        }
    }

    @Test
    fun `a refresh that ends after a sign-out does not bring the tokens back`() {
        runBlocking(Dispatchers.Default) {
            val transport = Transport().apply { gate = CompletableDeferred() }
            val storage = Storage(tokens(expiresInMs = 10_000))
            val keeper = keeper(transport, storage)
            val asking = async { keeper.accessToken() }
            transport.started.await()
            keeper.signedOut()
            transport.gate!!.complete(Unit)
            assertNull(asking.await())
            assertNull(storage.saved)
            assertEquals(false, keeper.isSignedIn())
        }
    }

    @Test
    fun `sign out revokes the refresh token and clears`() {
        runBlocking {
            val transport = Transport()
            val storage = Storage(tokens(expiresInMs = 3_600_000))
            val keeper = keeper(transport, storage)
            val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
            keeper.signOut(scope, waitMs = 5_000)
            assertEquals(1, transport.revokes.get())
            assertNull(storage.saved)
            assertEquals(false, keeper.isSignedIn())
            scope.cancel()
        }
    }

    @Test
    fun `sign out does not wait long for a revoke that hangs`() {
        runBlocking {
            val transport = Transport().apply { revokeGate = CompletableDeferred() }
            val storage = Storage(tokens(expiresInMs = 3_600_000))
            val keeper = keeper(transport, storage)
            val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
            withTimeout(2_000) { keeper.signOut(scope, waitMs = 50) }
            assertNull(storage.saved)
            assertEquals(false, keeper.isSignedIn())
            scope.cancel()
        }
    }

    @Test
    fun `sign out with nobody signed in revokes nothing`() {
        runBlocking {
            val transport = Transport()
            val keeper = keeper(transport, Storage(null))
            val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
            keeper.signOut(scope, waitMs = 50)
            assertEquals(0, transport.revokes.get())
            scope.cancel()
        }
    }

    @Test
    fun `each refresh asks for the auth of that moment, as for the pair saved with the tokens`() {
        runBlocking {
            val bodies = mutableListOf<String>()
            val transport = TvAuthTransport { _, body, _ ->
                bodies += body
                200 to """{"access_token":"new-at","expires_in":3600}"""
            }
            var pair = TvClientCredentials("old-id", "old-secret")
            val keeper = TvTokenKeeper(
                { TvAuth(transport, { throw IOException("not read for a refresh") }, pair) { clock } },
                Storage(tokens(expiresInMs = 10_000)),
            ) { clock }
            keeper.accessToken()
            pair = TvClientCredentials("new-id", "new-secret")
            clock += 3_600_000
            keeper.accessToken()
            assertTrue("\"old-id\"" in bodies[0], "the first refresh uses the pair of that time")
            assertTrue("\"new-id\"" in bodies[1], "the second refresh uses the pair of that time")
        }
    }

    @Test
    fun `a sign-out told by the client revokes the refresh token in the background`() {
        runBlocking {
            val transport = Transport()
            val storage = Storage(tokens(expiresInMs = 3_600_000))
            val keeper = keeper(transport, storage)
            keeper.signedOut()
            assertNull(storage.saved)
            assertEquals(false, keeper.isSignedIn())
            withTimeout(2_000) { transport.revokeStarted.await() }
            assertEquals(1, transport.revokes.get())
        }
    }

    @Test
    fun `a sign-out after a refused refresh token revokes nothing more`() {
        runBlocking {
            val transport = Transport(400 to """{"error":"invalid_grant"}""")
            val storage = Storage(tokens(expiresInMs = 10_000))
            val keeper = keeper(transport, storage)
            assertNull(keeper.accessToken())
            keeper.signedOut()
            background.coroutineContext[kotlinx.coroutines.Job]!!.children.forEach { it.join() }
            assertEquals(0, transport.revokes.get())
        }
    }

    @Test
    fun `a 401 right after a sign-in gets a real refresh`() {
        runBlocking {
            val transport = Transport()
            val storage = Storage(null)
            val keeper = keeper(transport, storage)
            keeper.signIn(TvTokens("at", "rt", clock + 3_600_000))
            clock += 1_000
            assertEquals("new-at", keeper.refreshed())
            assertEquals(1, transport.refreshes.get())
            assertEquals(true, keeper.isSignedIn())
        }
    }

    @Test
    fun `a sign-out cut short still forgets the tokens`() {
        runBlocking(Dispatchers.Default) {
            val transport = Transport().apply { revokeGate = CompletableDeferred() }
            val storage = Storage(tokens(expiresInMs = 3_600_000))
            val keeper = keeper(transport, storage)
            val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
            val signingOut = launch { keeper.signOut(scope, waitMs = 60_000) }
            withTimeout(2_000) { transport.revokeStarted.await() }
            // The caller's scope goes away (the activity is destroyed) while the revoke is waited for
            signingOut.cancelAndJoin()
            assertNull(storage.saved)
            assertEquals(false, keeper.isSignedIn())
            scope.cancel()
        }
    }
}
