package app.sapoche.core.tv

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class TvTapsTest {
    @Test
    fun oneTapWaitsAndStaysSingleWhenNothingFollows() {
        val taps = TvTaps()
        assertEquals(TvTap.Wait, taps.up(TvSide.MIDDLE, 0))
        assertTrue(taps.singleTap(TvTaps.DOUBLE_TAP_MS))
    }

    @Test
    fun aSingleTapIsOnlyToldOnce() {
        val taps = TvTaps()
        taps.up(TvSide.LEFT, 0)
        assertTrue(taps.singleTap(TvTaps.DOUBLE_TAP_MS))
        assertFalse(taps.singleTap(TvTaps.DOUBLE_TAP_MS + 10))
    }

    @Test
    fun twoTapsOnTheRightSeekForwardTenSeconds() {
        val taps = TvTaps()
        taps.up(TvSide.RIGHT, 0)
        assertEquals(TvTap.Do(TvAction.SeekBy(10_000), 10_000), taps.up(TvSide.RIGHT, 200))
        assertFalse(taps.singleTap(TvTaps.DOUBLE_TAP_MS))
    }

    @Test
    fun twoTapsOnTheLeftSeekBackTenSeconds() {
        val taps = TvTaps()
        taps.up(TvSide.LEFT, 0)
        assertEquals(TvTap.Do(TvAction.SeekBy(-10_000), 10_000), taps.up(TvSide.LEFT, 200))
    }

    @Test
    fun twoTapsInTheMiddleTogglePlay() {
        val taps = TvTaps()
        taps.up(TvSide.MIDDLE, 0)
        assertEquals(TvTap.Do(TvAction.TogglePlay, 0), taps.up(TvSide.MIDDLE, 200))
    }

    @Test
    fun moreTapsOnTheSameSideWithinTheStreakAddTenSecondsEach() {
        val taps = TvTaps()
        taps.up(TvSide.RIGHT, 0)
        taps.up(TvSide.RIGHT, 200)
        assertEquals(TvTap.Do(TvAction.SeekBy(10_000), 20_000), taps.up(TvSide.RIGHT, 600))
        assertEquals(TvTap.Do(TvAction.SeekBy(10_000), 30_000), taps.up(TvSide.RIGHT, 1_200))
    }

    @Test
    fun aTapAfterTheStreakEndedWaitsAgain() {
        val taps = TvTaps()
        taps.up(TvSide.RIGHT, 0)
        taps.up(TvSide.RIGHT, 200)
        assertEquals(TvTap.Wait, taps.up(TvSide.RIGHT, 200 + TvTaps.STREAK_MS + 1))
    }

    @Test
    fun aTapOnTheOtherSideEndsTheStreak() {
        val taps = TvTaps()
        taps.up(TvSide.RIGHT, 0)
        taps.up(TvSide.RIGHT, 200)
        assertEquals(TvTap.Wait, taps.up(TvSide.LEFT, 400))
    }

    @Test
    fun twoTapsTooFarApartAreTwoSingleTaps() {
        val taps = TvTaps()
        taps.up(TvSide.RIGHT, 0)
        assertTrue(taps.singleTap(TvTaps.DOUBLE_TAP_MS))
        assertEquals(TvTap.Wait, taps.up(TvSide.RIGHT, TvTaps.DOUBLE_TAP_MS + 100))
    }

    @Test
    fun theSideIsThePictureCutInThirds() {
        assertEquals(TvSide.LEFT, TvTouch.side(10f, 300f))
        assertEquals(TvSide.MIDDLE, TvTouch.side(150f, 300f))
        assertEquals(TvSide.RIGHT, TvTouch.side(290f, 300f))
        assertEquals(TvSide.MIDDLE, TvTouch.side(10f, 0f))
    }

    @Test
    fun aTouchOnTheProgressBarIsAPointOfTheVideoKeptInsideIt() {
        assertEquals(30_000L, TvTouch.position(100f, 400f, 120_000))
        assertEquals(0L, TvTouch.position(-20f, 400f, 120_000))
        assertEquals(120_000L, TvTouch.position(500f, 400f, 120_000))
        assertEquals(0L, TvTouch.position(100f, 0f, 120_000))
        assertEquals(0L, TvTouch.position(100f, 400f, -1))
    }
}
