package app.sapoche.tv

import app.sapoche.core.tv.TvCard
import app.sapoche.core.tv.TvChannel
import app.sapoche.core.tv.TvNudge
import app.sapoche.core.tv.TvPage
import app.sapoche.core.tv.TvShelf

/** The maps the TV screens receive over `app.sapoche/tv`. The keys are the Kotlin field names, a contract with lib/tv/tv_models.dart. */
object TvJson {

    fun card(card: TvCard): Map<String, Any?> = mapOf(
        "kind" to card.kind.name,
        "id" to card.id,
        "title" to card.title,
        "channel" to card.channel,
        "channelId" to card.channelId,
        "thumbUrl" to card.thumbUrl,
        "duration" to card.duration,
        "views" to card.views,
        "age" to card.age,
        "resumePercent" to card.resumePercent,
        "badges" to card.badges,
    )

    fun shelf(shelf: TvShelf): Map<String, Any?> = mapOf(
        "title" to shelf.title,
        "cards" to shelf.cards.map(::card),
        "more" to shelf.more,
        "moreFrom" to shelf.moreFrom.name,
    )

    fun shelves(shelves: List<TvShelf>): List<Map<String, Any?>> = shelves.map(::shelf)

    fun nudge(nudge: TvNudge): Map<String, Any?> = mapOf("title" to nudge.title, "text" to nudge.text)

    fun page(page: TvPage): Map<String, Any?> = mapOf(
        "shelves" to shelves(page.shelves),
        "nudge" to page.nudge?.let(::nudge),
    )

    fun channel(channel: TvChannel): Map<String, Any?> = mapOf(
        "id" to channel.id,
        "title" to channel.title,
        "handle" to channel.handle,
        "avatarUrl" to channel.avatarUrl,
        "bannerUrl" to channel.bannerUrl,
        "shelves" to shelves(channel.shelves),
    )
}
