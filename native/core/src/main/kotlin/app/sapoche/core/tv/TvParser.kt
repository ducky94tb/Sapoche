package app.sapoche.core.tv

import app.sapoche.core.at
import app.sapoche.core.elements
import app.sapoche.core.string
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.intOrNull

/** Turns the answers of YouTube's TV client into plain models. Every read is null-safe: what is missing is dropped. */
object TvParser {
    private const val LIVE_BADGE = "THUMBNAIL_OVERLAY_BADGE_STYLE_LIVE"

    fun page(root: JsonElement): TvPage {
        val nudge = root.findAll("feedNudgeRenderer").firstOrNull()?.let {
            val title = it.at("title").text() ?: return@let null
            TvNudge(title, it.at("subtitle").text().orEmpty())
        }
        return TvPage(pageShelves(root), nudge, subscribedChannels(root))
    }

    /** Prefix of the id of a subscribed channel's card; the rest is the params of its tab on Subscriptions. */
    const val SUBSCRIBED_CHANNEL = "subscribed:"

    /** Badge of a subscribed channel with videos not seen yet. */
    const val NEW_VIDEOS = "NEW_CONTENT"

    /**
     * The channels of Subscriptions' side tabs, in YouTube's order: a tab with a picture that browses FEsubscriptions with
     * params (the feed of that one channel). "All" and labels that cannot be chosen have no picture.
     */
    private fun subscribedChannels(root: JsonElement): List<TvCard> =
        root.findAll("tvSecondaryNavSectionRenderer").flatMap { it.at("tabs").elements() }.mapNotNull { item ->
            val tab = item.at("tabRenderer")
            val endpoint = tab.at("endpoint", "browseEndpoint")
            if (endpoint.at("browseId").string() != "FEsubscriptions") return@mapNotNull null
            val params = endpoint.at("params").string()?.takeIf { it.isNotEmpty() } ?: return@mapNotNull null
            val thumb = tab.at("thumbnail", "thumbnails").largest() ?: return@mapNotNull null
            val title = tab.at("title").let { it.string() ?: it.text() } ?: return@mapNotNull null
            TvCard(
                kind = TvKind.CHANNEL,
                id = SUBSCRIBED_CHANNEL + params,
                title = title,
                thumbUrl = thumb,
                badges = listOfNotNull(NEW_VIDEOS.takeIf { tab.at("presentationStyle", "style").string() == NEW_VIDEOS }),
            )
        }

    /**
     * The id of the channel a subscribed channel's feed is of: the channel most of its videos name, from the video's own
     * line or its "Go to channel" menu entry. Null when no video names one (a channel with nothing recent).
     */
    fun feedChannelId(root: JsonElement): String? {
        val named = root.findAll("tileRenderer").flatMap { tile ->
            val menu = tile.at("onLongPressCommand", "showMenuCommand", "menu", "menuRenderer", "items").elements()
                .mapNotNull { it.at("menuNavigationItemRenderer", "navigationEndpoint", "browseEndpoint", "browseId").string() }
            (listOfNotNull(card(JsonObject(mapOf("tileRenderer" to tile)))?.channelId) + menu).filter { it.startsWith("UC") }.distinct()
        }
        return named.groupingBy { it }.eachCount().maxByOrNull { it.value }?.key
    }

    /** A playlist's page (PL..., WL, LL): the list's title and its videos, from a `playlistVideoListRenderer`. */
    fun playlist(id: String, root: JsonElement): TvPlaylist {
        val list = root.findAll("playlistVideoListRenderer").firstOrNull()
        return TvPlaylist(
            id = id,
            title = root.findAll("entityMetadataRenderer").firstOrNull().at("title").text().orEmpty(),
            cards = list.at("contents").elements().mapNotNull(::card),
            more = list.at("continuations", "0", "nextContinuationData", "continuation").string(),
        )
    }

    /**
     * Every row of a continuation answer. A search's (through `search`) is a `sectionListContinuation` holding the next,
     * titled rows; a channel row's (through `browse`, recorded in channel_more.json) is a `horizontalListContinuation`, one
     * untitled row whose cards extend the row that asked.
     */
    fun more(root: JsonElement): List<TvShelf> {
        val list = root.at("continuationContents", "horizontalListContinuation")
        if (list != null) {
            val cards = list.at("items").elements().mapNotNull(::card)
            if (cards.isEmpty()) return emptyList()
            return listOf(
                TvShelf("", cards, list.at("continuations", "0", "nextContinuationData", "continuation").string()),
            )
        }
        return root.at("continuationContents", "sectionListContinuation", "contents").elements()
            .flatMap { it.findAll("shelfRenderer") }
            .mapNotNull(::shelf)
    }

    fun channel(id: String, root: JsonElement): TvChannel {
        val header = root.findAll("channelHeaderRenderer").firstOrNull()
        val handle = header.at("subtitle", "lineRenderer", "items").elements()
            .mapNotNull { it.at("lineItemRenderer", "text").text() }
            .firstOrNull { it.startsWith("@") }
        return TvChannel(
            id = id,
            title = header.at("title").text().orEmpty(),
            handle = handle,
            avatarUrl = header.at("avatar", "thumbnails").largest(),
            bannerUrl = header.at("backgroundImage", "thumbnails").largest(),
            shelves = shelves(root),
        )
    }

    fun watch(videoId: String, root: JsonElement): TvWatch {
        val meta = root.findAll("videoMetadataRenderer").firstOrNull()
        val owner = meta.at("owner", "videoOwnerRenderer") ?: root.findAll("videoOwnerRenderer").firstOrNull()
        val next = root.findAll("singleColumnWatchNextResults").firstOrNull()
        return TvWatch(
            videoId = videoId,
            title = meta.at("title").text().orEmpty(),
            channel = owner.at("title").text(),
            channelId = owner.at("navigationEndpoint", "browseEndpoint", "browseId").string(),
            date = meta.at("dateText").text(),
            related = next?.let(::shelves).orEmpty(),
        )
    }

    /** A card from a `lockupViewModel` or a `tileRenderer`, given as itself or wrapped under its name; else null. */
    fun card(item: JsonElement): TvCard? {
        item.at("lockupViewModel")?.let { return lockup(it) }
        item.at("tileRenderer")?.let { return tile(it) }
        return when {
            item.at("contentType").string()?.startsWith("LOCKUP_CONTENT_TYPE_") == true -> lockup(item)
            item.at("contentType").string()?.startsWith("TILE_CONTENT_TYPE_") == true -> tile(item)
            else -> null
        }
    }

    /**
     * The rows of a browse page, in the order they appear: titled `shelfRenderer`s (home, subscriptions, library), and
     * the single list of a page that is one (history's `gridRenderer`, Watch later's and liked's `playlistVideoListRenderer`).
     */
    private fun pageShelves(root: JsonElement): List<TvShelf> {
        val found = ArrayList<TvShelf>()
        val title = root.findAll("tvSurfaceHeaderRenderer").firstOrNull().at("title").text()
        fun walk(node: JsonElement) {
            when (node) {
                is JsonObject -> node.forEach { (k, v) ->
                    when (k) {
                        "shelfRenderer" -> shelf(v)?.let(found::add)
                        "gridRenderer" -> listShelf(title, v.at("items"), v)?.let(found::add)
                        "playlistVideoListRenderer" -> {
                            val heading = root.findAll("entityMetadataRenderer").firstOrNull().at("title").text() ?: title
                            listShelf(heading, v.at("contents"), v)?.let(found::add)
                        }
                        else -> walk(v)
                    }
                }
                is JsonArray -> node.forEach(::walk)
                else -> Unit
            }
        }
        walk(root)
        return found
    }

    private fun listShelf(title: String?, items: JsonElement?, list: JsonElement): TvShelf? {
        val cards = items.elements().mapNotNull(::card)
        if (cards.isEmpty()) return null
        return TvShelf(
            title.orEmpty(),
            cards,
            list.at("continuations", "0", "nextContinuationData", "continuation").string(),
        )
    }

    private fun shelves(root: JsonElement): List<TvShelf> = root.findAll("shelfRenderer").mapNotNull(::shelf)

    private fun shelf(node: JsonElement): TvShelf? {
        val list = node.at("content", "horizontalListRenderer")
        val cards = list.at("items").elements().mapNotNull(::card)
        if (cards.isEmpty()) return null
        val title = node.at("headerRenderer", "shelfHeaderRenderer", "avatarLockup", "avatarLockupRenderer", "title").text()
        return TvShelf(
            title.orEmpty(),
            cards,
            list.at("continuations", "0", "nextContinuationData", "continuation").string(),
        )
    }

    private fun lockup(n: JsonElement): TvCard? {
        val id = n.at("contentId").string()?.takeIf { it.isNotEmpty() } ?: return null
        val meta = n.at("metadata", "lockupMetadataViewModel")
        val title = meta.at("title", "content").string()?.takeIf { it.isNotEmpty() } ?: return null
        val rows = meta.at("metadata", "contentMetadataViewModel", "metadataRows").elements()
        fun part(row: Int, i: Int) = rows.getOrNull(row).at("metadataParts", i.toString(), "text", "content").string()
        val image = n.at("contentImage", "thumbnailViewModel")
        val overlays = image.at("overlays").elements()
        val badgeViews = overlays.flatMap { it.at("thumbnailBottomOverlayViewModel", "badges").elements() }
            .mapNotNull { it.at("thumbnailBadgeViewModel") }
        val live = badgeViews.any { it.at("badgeStyle").string() == LIVE_BADGE }
        val kind = when (n.at("contentType").string()) {
            "LOCKUP_CONTENT_TYPE_VIDEO", "LOCKUP_CONTENT_TYPE_MUSIC" -> if (live) TvKind.LIVE else TvKind.VIDEO
            "LOCKUP_CONTENT_TYPE_SHORT" -> TvKind.SHORT
            "LOCKUP_CONTENT_TYPE_PLAYLIST" -> TvKind.PLAYLIST
            "LOCKUP_CONTENT_TYPE_CHANNEL" -> TvKind.CHANNEL
            else -> return null
        }
        val thumb = (image ?: n.at("contentImage", "collectionThumbnailViewModel", "primaryThumbnail", "thumbnailViewModel"))
            .at("image", "sources").largest()
        val channelId = n.at("rendererContext", "commandContext", "onLongPress").findAll("menuNavigationItemRenderer")
            .firstOrNull { item -> item.at("text").text()?.trim().equals("Go to channel", ignoreCase = true) }
            .at("navigationEndpoint", "browseEndpoint", "browseId").string()
        return TvCard(
            kind = kind,
            id = id,
            title = title,
            channel = part(0, 0),
            channelId = channelId,
            thumbUrl = thumb,
            duration = if (live) null else badgeViews.firstOrNull()?.at("text").string(),
            views = part(1, 0),
            age = part(1, 1),
            badges = rows.flatMap { it.at("badges").elements() }
                .mapNotNull { it.at("badgeViewModel", "badgeText").string() },
        )
    }

    /** A shortcut tile (a "wormhole"): its title sits in a header overlay, its target is the browse id it opens. */
    private fun page(n: JsonElement, browseId: String): TvCard? {
        val title = n.at("header", "tileHeaderRenderer", "thumbnailOverlays").elements()
            .firstNotNullOfOrNull { it.at("tileMetadataRenderer", "title").text() }
            ?: n.at("metadata", "tileMetadataRenderer", "title").text()
            ?: return null
        return TvCard(
            kind = TvKind.PAGE,
            id = browseId,
            title = title,
            thumbUrl = n.at("header", "tileHeaderRenderer", "thumbnail", "thumbnails").largest(),
        )
    }

    private fun tile(n: JsonElement): TvCard? {
        val target = n.at("onSelectCommand", "browseEndpoint", "browseId").string()
        if (n.at("contentType").string() != "TILE_CONTENT_TYPE_PLAYLIST" && target != null && (target.startsWith("FE") || target.startsWith("VL"))) return page(n, target)
        val id = n.at("contentId").string()?.takeIf { it.isNotEmpty() } ?: return null
        val meta = n.at("metadata", "tileMetadataRenderer")
        val title = meta.at("title").text() ?: return null
        val overlays = n.at("header", "tileHeaderRenderer", "thumbnailOverlays").elements()
        val status = overlays.firstNotNullOfOrNull { it.at("thumbnailOverlayTimeStatusRenderer") }
        val live = status.at("style").string() == "LIVE"
        val kind = when (n.at("contentType").string()) {
            "TILE_CONTENT_TYPE_VIDEO" -> if (live) TvKind.LIVE else TvKind.VIDEO
            "TILE_CONTENT_TYPE_SHORTS" -> TvKind.SHORT
            "TILE_CONTENT_TYPE_PLAYLIST" -> TvKind.PLAYLIST
            "TILE_CONTENT_TYPE_CHANNEL" -> TvKind.CHANNEL
            else -> return null
        }
        val lines = meta.at("lines").elements().map { it.at("lineRenderer", "items").elements() }
        val first = lines.getOrNull(0)?.firstOrNull().at("lineItemRenderer", "text", "runs", "0")
        val second = lines.getOrNull(1).orEmpty().mapNotNull { it.at("lineItemRenderer") }
        val facts = second.mapNotNull { it.at("text").text() }.filter { it != "•" }
        return TvCard(
            kind = kind,
            id = id,
            title = title,
            channel = first.at("text").string(),
            channelId = first.at("navigationEndpoint", "browseEndpoint", "browseId").string(),
            thumbUrl = n.at("header", "tileHeaderRenderer", "thumbnail", "thumbnails").largest(),
            duration = if (live) null else status.at("text", "simpleText").string(),
            views = facts.getOrNull(0),
            age = facts.getOrNull(1),
            resumePercent = overlays.firstNotNullOfOrNull { it.at("thumbnailOverlayResumePlaybackRenderer") }
                .at("percentDurationWatched").let { (it as? JsonPrimitive)?.intOrNull },
            badges = second.mapNotNull { it.at("badge", "metadataBadgeRenderer", "label").string() },
        )
    }

    /** The widest picture of a list of `{url, width}`; an address without its scheme (`//yt3...`, avatars) gets https. */
    private fun JsonElement?.largest(): String? =
        elements().maxByOrNull { (it.at("width") as? JsonPrimitive)?.intOrNull ?: 0 }.at("url").string()
            ?.let { if (it.startsWith("//")) "https:$it" else it }

    /** A text that is `simpleText` or a list of `runs`, joined. */
    private fun JsonElement?.text(): String? =
        at("simpleText").string()
            ?: at("runs").elements().joinToString("") { it.at("text").string().orEmpty() }.takeIf { it.isNotEmpty() }

    /** Every value under [key], wherever it is in the tree; a match is not searched further. */
    private fun JsonElement?.findAll(key: String): List<JsonElement> {
        val found = ArrayList<JsonElement>()
        fun walk(node: JsonElement) {
            when (node) {
                is JsonObject -> node.forEach { (k, v) -> if (k == key) found += v else walk(v) }
                is JsonArray -> node.forEach(::walk)
                else -> Unit
            }
        }
        this?.let(::walk)
        return found
    }
}
