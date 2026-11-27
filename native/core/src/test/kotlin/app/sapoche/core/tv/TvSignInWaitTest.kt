package app.sapoche.core.tv

import kotlinx.coroutines.runBlocking
import java.io.IOException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class TvSignInWaitTest {
    private val page = """clientId:"test-id",u:"test-secret""""
    private var clock = 0L
    private val sleeps = mutableListOf<Long>()
    private val failures = mutableListOf<String>()

    /** Each poll takes the next answer: a status and body, or an IOException to throw. */
    private class Script(vararg answers: Any) : TvAuthTransport {
        private val queue = ArrayDeque(answers.toList())
        var polls = 0
        override suspend fun post(url: String, body: String, contentType: String): Pair<Int, String> {
            polls++
            val next = queue.removeFirstOrNull() ?: (400 to """{"error":"authorization_pending"}""")
            if (next is IOException) throw next
            @Suppress("UNCHECKED_CAST")
            return next as Pair<Int, String>
        }
    }

    private val pending = 400 to """{"error":"authorization_pending"}"""
    private val approved = 200 to """{"access_token":"at","refresh_token":"rt","expires_in":3600}"""

    private fun code(expiresIn: Int = 300, interval: Int = 5) = TvDeviceCode("dev", "ABC-DEF", "https://www.google.com/device", expiresIn, interval)

    private suspend fun wait(script: Script, code: TvDeviceCode = code()): TvPoll =
        TvSignInWait(TvAuth(script, { page }, null) { clock }, { clock }, { ms -> sleeps += ms; clock += ms }) {
            failures += it.javaClass.simpleName
        }.waitFor(code)

    @Test
    fun `polls at the code's interval until approved`() {
        runBlocking {
            val script = Script(pending, pending, approved)
            val got = wait(script)
            assertEquals(TvPoll.Approved(TvTokens("at", "rt", clock + 3_600_000)), got)
            assertEquals(listOf(5_000L, 5_000L, 5_000L), sleeps)
            assertEquals(3, script.polls)
        }
    }

    @Test
    fun `slow down raises the interval for the polls after it`() {
        runBlocking {
            val slow = 400 to """{"error":"slow_down"}"""
            wait(Script(slow, slow, approved))
            assertEquals(listOf(5_000L, 10_000L, 15_000L), sleeps)
        }
    }

    @Test
    fun `a network failure keeps polling at the same interval, and is told by its kind`() {
        runBlocking {
            val script = Script(IOException("no route"), pending, approved)
            assertTrue(wait(script) is TvPoll.Approved)
            assertEquals(listOf(5_000L, 5_000L, 5_000L), sleeps)
            assertEquals(listOf("IOException"), failures)
        }
    }

    @Test
    fun `denied and expired end the wait`() {
        runBlocking {
            assertEquals(TvPoll.Denied, wait(Script(pending, 400 to """{"error":"access_denied"}""")))
            assertEquals(TvPoll.Expired, wait(Script(400 to """{"error":"expired_token"}""")))
        }
    }

    @Test
    fun `the code's expiry ends the wait even when YouTube cannot be reached`() {
        runBlocking {
            val failing = Array<Any>(100) { IOException("offline") }
            val script = Script(*failing)
            assertEquals(TvPoll.Expired, wait(script, code(expiresIn = 30, interval = 5)))
            assertEquals(6, script.polls)
            assertTrue(clock <= 30_000)
        }
    }
}
