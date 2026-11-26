package app.sapoche.core.tv

enum class TvKind { VIDEO, SHORT, LIVE, PLAYLIST, CHANNEL }

/** One thing to look at in a row: a video, a short, a live stream, a playlist or a channel. */
data class TvCard(
    val kind: TvKind,
    val id: String,
    val title: String,
    val channel: String? = null,
    val channelId: String? = null,
    val thumbUrl: String? = null,
    val duration: String? = null,
    val views: String? = null,
    val age: String? = null,
    val resumePercent: Int? = null,
    val badges: List<String> = emptyList(),
)

/** A row of cards. [more] is the token that asks for the row's next cards. */
data class TvShelf(val title: String, val cards: List<TvCard>, val more: String? = null)

/** The message YouTube shows instead of rows when nobody is signed in. */
data class TvNudge(val title: String, val text: String)

data class TvPage(val shelves: List<TvShelf>, val nudge: TvNudge? = null)

data class TvChannel(
    val id: String,
    val title: String,
    val handle: String?,
    val avatarUrl: String?,
    val bannerUrl: String?,
    val shelves: List<TvShelf>,
)

data class TvWatch(
    val videoId: String,
    val title: String,
    val channel: String?,
    val channelId: String?,
    val date: String?,
    val related: List<TvShelf>,
)
