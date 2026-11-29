package app.sapoche.core.tv

/**
 * PAGE is a shortcut to another browse page (history, a library list); its [TvCard.id] is the browse id (FE..., VL...).
 * PLAYLIST's id is a playlist id (PL..., WL, LL).
 */
enum class TvKind { VIDEO, SHORT, LIVE, PLAYLIST, CHANNEL, PAGE }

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

/**
 * The endpoint a continuation token is asked through: the one whose answer it came in. A search's token goes back to
 * `search`, a browse's (home, a channel) to `browse`; YouTube turns a token away at the other one.
 */
enum class TvEndpoint(val path: String) { BROWSE("browse"), SEARCH("search") }

/** A row of cards. [more] is the token that asks for the row's next cards, through [moreFrom]. */
data class TvShelf(
    val title: String,
    val cards: List<TvCard>,
    val more: String? = null,
    val moreFrom: TvEndpoint = TvEndpoint.BROWSE,
)

/** The message YouTube shows instead of rows when nobody is signed in. */
data class TvNudge(val title: String, val text: String)

/**
 * A browse page: its rows, and on Subscriptions the [channels] the person subscribes to (cards of [TvKind.CHANNEL] whose id
 * is [TvParser.SUBSCRIBED_CHANNEL] and the tab's params: [TvClient.channel] finds the channel's own id from it).
 */
data class TvPage(val shelves: List<TvShelf>, val nudge: TvNudge? = null, val channels: List<TvCard> = emptyList())

/** A playlist's page: its [title], its videos, and [more], the token for the next ones (asked through browse). */
data class TvPlaylist(val id: String, val title: String, val cards: List<TvCard>, val more: String?)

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
