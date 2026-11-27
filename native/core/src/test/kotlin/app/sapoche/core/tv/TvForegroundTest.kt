package app.sapoche.core.tv

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class TvForegroundTest {
    @Test
    fun `nothing plays before the screen has started`() {
        val screen = TvForeground<String>()
        assertFalse(screen.mayPlay("a"))
        assertEquals("a", screen.start())
    }

    @Test
    fun `while started a video plays at once and nothing waits`() {
        val screen = TvForeground<String>()
        assertNull(screen.start())
        assertTrue(screen.mayPlay("a"))
        screen.stop()
        assertNull(screen.start())
    }

    @Test
    fun `a video asked for after the screen stopped waits for it to start again, and plays once`() {
        val screen = TvForeground<String>()
        screen.start()
        screen.stop()
        // What plays next arrived from YouTube after the person left: no sound in the background
        assertFalse(screen.mayPlay("next"))
        assertFalse(screen.mayPlay("later"))
        assertEquals("later", screen.start())
        screen.stop()
        assertNull(screen.start())
    }
}
