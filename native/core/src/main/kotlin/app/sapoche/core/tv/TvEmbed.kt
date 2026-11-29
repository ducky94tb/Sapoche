package app.sapoche.core.tv

/** What YouTube's embedded player tells the TV's screen around it (see [TvEmbed.event]). */
sealed interface TvEmbedEvent {
    data object Ready : TvEmbedEvent

    /** Playing, or on its way to (buffering), or not: paused. */
    data class Playing(val playing: Boolean) : TvEmbedEvent
    data object Ended : TvEmbedEvent
    data class Progress(val positionMs: Long, val durationMs: Long) : TvEmbedEvent

    /** The player's own error code (its `onError`): the video does not play in it. */
    data class Failed(val code: Int) : TvEmbedEvent
}

/**
 * YouTube's embedded player (its IFrame API) on a page of the TV's own, for a video whose streams YouTube will not give
 * the app: made-for-kids videos above all. YouTube's player then plays it as on any web page, with its logo, its controls
 * and whatever ads YouTube shows; the remote drives it through the page's functions `toggle()`, `play()`, `pause()` and
 * `seekBy(seconds)`, and the page tells what happens through `sapoche.send(text)`, read by [event].
 */
object TvEmbed {
    /** The address the page is loaded under. YouTube's player wants one that names the app (it refuses a page without). */
    const val ORIGIN = "https://app.sapoche"

    /** The name the page reaches the app by. */
    const val BRIDGE = "sapoche"

    private val VIDEO_ID = Regex("^[A-Za-z0-9_-]{11}$")

    /** The page that plays [videoId] from [startSeconds]; an id that is not a YouTube video id is refused, as it goes into the script. */
    fun page(videoId: String, startSeconds: Long): String {
        require(VIDEO_ID.matches(videoId)) { "not a YouTube video id: $videoId" }
        val start = startSeconds.coerceAtLeast(0)
        return """
            <!DOCTYPE html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">
            <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}#player{position:fixed;inset:0;width:100%;height:100%}</style>
            </head><body><div id="player"></div>
            <script src="https://www.youtube.com/iframe_api"></script>
            <script>
            var player = null;
            function send(text) { try { $BRIDGE.send(text); } catch (e) {} }
            function onYouTubeIframeAPIReady() {
              player = new YT.Player('player', { width: '100%', height: '100%', videoId: '$videoId',
                playerVars: { autoplay: 1, playsinline: 1, controls: 1, rel: 0, start: $start, origin: '$ORIGIN' },
                events: {
                  onReady: function (e) { send('ready'); e.target.playVideo(); },
                  onStateChange: function (e) { send('state ' + e.data); progress(); },
                  onError: function (e) { send('error ' + e.data); }
                }});
              setInterval(progress, 1000);
            }
            function progress() {
              if (!player || !player.getCurrentTime) return;
              send('time ' + player.getCurrentTime() + ' ' + (player.getDuration() || 0));
            }
            function play() { if (player) player.playVideo(); }
            function pause() { if (player) player.pauseVideo(); }
            function toggle() { if (!player) return; if (player.getPlayerState() == 1 || player.getPlayerState() == 3) player.pauseVideo(); else player.playVideo(); }
            // Presses in a row add up: the next one builds on where the last one sent the video, which the player may
            // not have reached yet (its time is still the old one while it seeks)
            var pendingSeek = null, pendingTimer = null;
            function seekBy(seconds) {
              if (!player) return;
              var from = pendingSeek != null ? pendingSeek : player.getCurrentTime();
              var duration = player.getDuration() || 0;
              pendingSeek = Math.max(0, from + seconds);
              if (duration > 0) pendingSeek = Math.min(pendingSeek, duration);
              player.seekTo(pendingSeek, true);
              clearTimeout(pendingTimer);
              pendingTimer = setTimeout(function () { pendingSeek = null; }, 1500);
              send('time ' + pendingSeek + ' ' + duration);
            }
            </script></body></html>
        """.trimIndent()
    }

    /** What a message of the page says; null for one it should not send. */
    fun event(text: String): TvEmbedEvent? {
        val parts = text.trim().split(' ')
        return when (parts[0]) {
            "ready" -> TvEmbedEvent.Ready.takeIf { parts.size == 1 }
            "state" -> when (parts.getOrNull(1)?.toIntOrNull()) {
                0 -> TvEmbedEvent.Ended
                1, 3 -> TvEmbedEvent.Playing(true)
                2 -> TvEmbedEvent.Playing(false)
                else -> null
            }
            "time" -> {
                val position = parts.getOrNull(1)?.toDoubleOrNull() ?: return null
                val duration = parts.getOrNull(2)?.toDoubleOrNull() ?: return null
                TvEmbedEvent.Progress((position * 1000).toLong(), (duration * 1000).toLong())
            }
            "error" -> parts.getOrNull(1)?.toIntOrNull()?.let { TvEmbedEvent.Failed(it) }
            else -> null
        }
    }

    /** The technical line under the message when YouTube's player could not play the video (its error [code]). */
    fun detail(code: Int): String = "embedded player error $code" + when (code) {
        2 -> ": the video id was not accepted"
        5 -> ": the TV's web player cannot play this video"
        100 -> ": the video was removed or is private"
        101, 150 -> ": the owner does not allow this video outside YouTube"
        153 -> ": YouTube did not accept the player's set-up"
        else -> ""
    }
}
