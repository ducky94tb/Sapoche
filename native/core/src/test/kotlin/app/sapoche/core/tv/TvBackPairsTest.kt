package app.sapoche.core.tv

import app.sapoche.core.tv.TvBackPairs.Way
import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class TvBackPairsTest {
    @Test
    fun `a callback after the key is the same press`() {
        val pairs = TvBackPairs()
        assertFalse(pairs.isTwin(Way.KEY, 1_000))
        assertTrue(pairs.isTwin(Way.CALLBACK, 1_010))
    }

    @Test
    fun `a key after the callback is the same press, even when stamped before it`() {
        val pairs = TvBackPairs()
        assertFalse(pairs.isTwin(Way.CALLBACK, 1_010))
        assertTrue(pairs.isTwin(Way.KEY, 1_000))
    }

    @Test
    fun `a callback after a long hold and release is still the same press`() {
        val pairs = TvBackPairs()
        assertFalse(pairs.isTwin(Way.KEY, 1_000))
        pairs.held(Way.KEY, 1_500)
        pairs.held(Way.KEY, 2_000)
        assertTrue(pairs.isTwin(Way.CALLBACK, 2_020))
    }

    @Test
    fun `presses that come only as keys are all taken`() {
        val pairs = TvBackPairs()
        assertFalse(pairs.isTwin(Way.KEY, 1_000))
        assertFalse(pairs.isTwin(Way.KEY, 1_100))
        assertFalse(pairs.isTwin(Way.KEY, 1_200))
    }

    @Test
    fun `presses that come only as callbacks are all taken`() {
        val pairs = TvBackPairs()
        assertFalse(pairs.isTwin(Way.CALLBACK, 1_000))
        assertFalse(pairs.isTwin(Way.CALLBACK, 1_100))
    }

    @Test
    fun `two quick presses that come both ways are two presses`() {
        val pairs = TvBackPairs()
        assertFalse(pairs.isTwin(Way.KEY, 1_000))
        assertTrue(pairs.isTwin(Way.CALLBACK, 1_005))
        assertFalse(pairs.isTwin(Way.KEY, 1_200))
        assertTrue(pairs.isTwin(Way.CALLBACK, 1_205))
    }

    @Test
    fun `a callback long after a key is a press of its own`() {
        val pairs = TvBackPairs()
        assertFalse(pairs.isTwin(Way.KEY, 1_000))
        assertFalse(pairs.isTwin(Way.CALLBACK, 5_000))
    }
}
