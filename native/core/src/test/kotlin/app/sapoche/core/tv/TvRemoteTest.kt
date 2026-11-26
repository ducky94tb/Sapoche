package app.sapoche.core.tv

import kotlin.test.Test
import kotlin.test.assertEquals

class TvRemoteTest {
    @Test
    fun pictureOkTogglesPlay() {
        assertEquals(TvAction.TogglePlay, TvRemote.action(TvKey.OK, TvLayer.PICTURE, 0))
    }

    @Test
    fun picturePlayPauseKeyTogglesPlay() {
        assertEquals(TvAction.TogglePlay, TvRemote.action(TvKey.PLAY_PAUSE, TvLayer.PICTURE, 0))
    }

    @Test
    fun pictureLeftOnFirstRepeatSeeksBackTenSeconds() {
        assertEquals(TvAction.SeekBy(-10_000L), TvRemote.action(TvKey.LEFT, TvLayer.PICTURE, 0))
    }

    @Test
    fun pictureRightAtRepeatFiveSeeksForwardSixtySeconds() {
        assertEquals(TvAction.SeekBy(60_000L), TvRemote.action(TvKey.RIGHT, TvLayer.PICTURE, 5))
    }

    @Test
    fun pictureDownShowsControls() {
        assertEquals(TvAction.Show(TvLayer.CONTROLS), TvRemote.action(TvKey.DOWN, TvLayer.PICTURE, 0))
    }

    @Test
    fun pictureUpShowsControls() {
        assertEquals(TvAction.Show(TvLayer.CONTROLS), TvRemote.action(TvKey.UP, TvLayer.PICTURE, 0))
    }

    @Test
    fun pictureBackLeaves() {
        assertEquals(TvAction.Leave, TvRemote.action(TvKey.BACK, TvLayer.PICTURE, 0))
    }

    @Test
    fun controlsBackShowsPicture() {
        assertEquals(TvAction.Show(TvLayer.PICTURE), TvRemote.action(TvKey.BACK, TvLayer.CONTROLS, 0))
    }

    @Test
    fun controlsOtherKeyIsPassedToControls() {
        assertEquals(TvAction.PassToControls, TvRemote.action(TvKey.OK, TvLayer.CONTROLS, 0))
    }

    @Test
    fun menuBackShowsControls() {
        assertEquals(TvAction.Show(TvLayer.CONTROLS), TvRemote.action(TvKey.BACK, TvLayer.MENU, 0))
    }

    @Test
    fun fastForwardSeeksForwardInAnyLayer() {
        assertEquals(TvAction.SeekBy(10_000L), TvRemote.action(TvKey.FAST_FORWARD, TvLayer.CONTROLS, 0))
    }

    @Test
    fun rewindSeeksBackInAnyLayer() {
        assertEquals(TvAction.SeekBy(-60_000L), TvRemote.action(TvKey.REWIND, TvLayer.MENU, 5))
    }

    @Test
    fun nextPlaysNextInAnyLayer() {
        assertEquals(TvAction.PlayNext, TvRemote.action(TvKey.NEXT, TvLayer.CONTROLS, 0))
    }

    @Test
    fun playGivesPlayInAnyLayer() {
        assertEquals(TvAction.Play, TvRemote.action(TvKey.PLAY, TvLayer.MENU, 0))
    }

    @Test
    fun pauseGivesPauseInAnyLayer() {
        assertEquals(TvAction.Pause, TvRemote.action(TvKey.PAUSE, TvLayer.CONTROLS, 0))
    }

    @Test
    fun playPauseTogglesEvenWithTheControlsShown() {
        assertEquals(TvAction.TogglePlay, TvRemote.action(TvKey.PLAY_PAUSE, TvLayer.CONTROLS, 0))
    }

    @Test
    fun playPauseTogglesInTheMenu() {
        assertEquals(TvAction.TogglePlay, TvRemote.action(TvKey.PLAY_PAUSE, TvLayer.MENU, 0))
    }

    @Test
    fun menuOtherKeyIsPassedToControls() {
        assertEquals(TvAction.PassToControls, TvRemote.action(TvKey.LEFT, TvLayer.MENU, 0))
    }

    @Test
    fun seekStepIsTenSecondsForTheFirstThreeRepeats() {
        assertEquals(10_000L, TvRemote.seekStep(0))
        assertEquals(10_000L, TvRemote.seekStep(1))
        assertEquals(10_000L, TvRemote.seekStep(2))
    }

    @Test
    fun seekStepIsTwentySecondsAtRepeatThree() {
        assertEquals(20_000L, TvRemote.seekStep(3))
    }

    @Test
    fun seekStepIsThirtySecondsAtRepeatFour() {
        assertEquals(30_000L, TvRemote.seekStep(4))
    }

    @Test
    fun seekStepIsSixtySecondsFromRepeatFiveOn() {
        assertEquals(60_000L, TvRemote.seekStep(5))
        assertEquals(60_000L, TvRemote.seekStep(9))
    }

    @Test
    fun heldBackDoesNothingInAnyLayer() {
        // A held Back (or a remote's spurious repeat) must not step through the layers and out of the player
        for (layer in TvLayer.entries) {
            assertEquals(TvAction.Ignore, TvRemote.action(TvKey.BACK, layer, 1), "$layer")
            assertEquals(TvAction.Ignore, TvRemote.action(TvKey.BACK, layer, 5), "$layer")
        }
    }
}
