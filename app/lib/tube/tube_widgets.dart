import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_settings.dart';
import '../data/backend.dart';
import '../data/recent_searches.dart';
import '../strings.dart';
import '../tv/tv_backend.dart';
import '../tv/tv_models.dart';
import '../ui/widgets/cached_cover.dart';
import 'tube_player.dart';

/// What every screen of the YouTube mode reaches: the YouTube side, the player, the settings.
class TubeScope extends InheritedWidget {
  const TubeScope({
    super.key,
    required this.tv,
    required this.player,
    required this.settings,
    required this.backend,
    this.recents,
    required super.child,
  });

  final TvBackend tv;
  final TubeController player;
  final AppSettings settings;
  final Backend backend;
  final RecentSearches? recents;

  static TubeScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TubeScope>()!;

  /// The scope without depending on it: for initState, dispose and callbacks.
  static TubeScope read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<TubeScope>()!;

  @override
  bool updateShouldNotify(TubeScope old) =>
      tv != old.tv ||
      player != old.player ||
      settings != old.settings ||
      backend != old.backend;
}

/// The routes of a tab's pages.
abstract final class TubeRoutes {
  static const channel = '/tube/channel';
  static const playlist = '/tube/playlist';
  static const page = '/tube/page';
  static const search = '/tube/search';
  static const signIn = '/tube/sign-in';
}

/// A page's id and the title to show while it loads.
class TubePageArgs {
  const TubePageArgs({required this.id, required this.title});

  final String id;
  final String title;
}

/// Opens [card]: a video plays in the sheet, a channel, playlist or page opens in the tab it was touched in.
Future<void> tubeOpen(BuildContext context, TvCard card) async {
  switch (card.kind) {
    case TvKind.video || TvKind.short || TvKind.live:
      await TubeScope.read(context).player.open(card);
    case TvKind.channel:
      await Navigator.of(context)
          .pushNamed(TubeRoutes.channel, arguments: card.id);
    case TvKind.playlist:
      await Navigator.of(context).pushNamed(
        TubeRoutes.playlist,
        arguments: TubePageArgs(id: card.id, title: card.title),
      );
    case TvKind.page:
      await Navigator.of(context).pushNamed(
        TubeRoutes.page,
        arguments: TubePageArgs(id: card.id, title: card.title),
      );
  }
}

/// The message of a page that could not load (with Try again), had nothing, or wants a sign-in.
class TubeMessage extends StatelessWidget {
  const TubeMessage({
    super.key,
    required this.text,
    this.action,
    this.onAction,
    this.icon,
    this.title,
    this.secondaryAction,
    this.onSecondary,
  });

  final String text;
  final String? action;
  final VoidCallback? onAction;
  final IconData? icon;
  final String? title;

  /// A second button under the first.
  final String? secondaryAction;
  final VoidCallback? onSecondary;

  /// The message for [error]: no network, or anything else.
  static String errorText(Object? error) =>
      error is PlatformException && error.code == 'network'
      ? S.tvNoConnection
      : S.tvLoadFailed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon ?? Icons.smart_display_outlined,
              size: 56,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            if (title != null) ...[
              Text(
                title!,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              text,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
            if (action != null) ...[
              const SizedBox(height: 20),
              FilledButton(onPressed: onAction, child: Text(action!)),
            ],
            if (secondaryAction != null) ...[
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: onSecondary,
                child: Text(secondaryAction!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A picture from YouTube, decoded at the size it is shown.
class TubeThumb extends StatelessWidget {
  const TubeThumb({
    super.key,
    required this.url,
    this.width,
    this.fit = BoxFit.cover,
  });

  final String? url;
  final double? width;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final url = this.url;
    final scheme = Theme.of(context).colorScheme;
    if (url == null || url.isEmpty) {
      return ColoredBox(color: scheme.surfaceContainerHighest);
    }
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final w = width ?? MediaQuery.sizeOf(context).width;
    return Image(
      image: ResizeImage.resizeIfNeeded(
        (w * dpr).round(),
        null,
        CachedCover(url),
      ),
      fit: fit,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) =>
          ColoredBox(color: scheme.surfaceContainerHighest),
      frameBuilder: (context, child, frame, sync) => frame == null && !sync
          ? ColoredBox(color: scheme.surfaceContainerHighest)
          : child,
    );
  }
}

bool _isLive(TvCard card) =>
    card.kind == TvKind.live ||
    card.badges.any((b) => b.toLowerCase() == 'live');

String _meta(TvCard card, {bool channel = true}) => [
  if (channel) card.channel,
  card.views,
  card.age,
].whereType<String>().where((s) => s.isNotEmpty).join(' · ');

/// The badges on a video's picture: its length or LIVE, and how much of it was watched.
class _Overlays extends StatelessWidget {
  const _Overlays({required this.card});

  final TvCard card;

  @override
  Widget build(BuildContext context) {
    final resume = card.resumePercent;
    final live = _isLive(card);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (live)
          Positioned(
            right: 6,
            bottom: 6,
            child: _Badge(S.tvLive, color: const Color(0xFFD32F2F)),
          )
        else if (card.duration != null && card.duration!.isNotEmpty)
          Positioned(
            right: 6,
            bottom: 6,
            child: _Badge(card.duration!, color: const Color(0xCC000000)),
          ),
        if (resume != null && resume > 0)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 3,
            child: Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: (resume / 100).clamp(0.0, 1.0),
                child: const ColoredBox(
                  color: Color(0xFFE53935),
                  child: SizedBox.expand(),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, {required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(4),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

/// A video of a feed: its picture the width of the screen, the title in two lines, who, how many and when under it.
class TubeVideoCard extends StatelessWidget {
  const TubeVideoCard({super.key, required this.card, required this.onTap});

  final TvCard card;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      key: ValueKey('tube-card-${card.id}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  TubeThumb(url: card.thumbUrl),
                  _Overlays(card: card),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    card.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _meta(card),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A video in a list beside others (related videos, a playlist): a small picture on the left, the words on the right.
class TubeCompactCard extends StatelessWidget {
  const TubeCompactCard({
    super.key,
    required this.card,
    required this.onTap,
    this.leading,
  });

  final TvCard card;
  final VoidCallback onTap;

  /// Before the picture: a playlist's position.
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      key: ValueKey('tube-card-${card.id}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ?leading,
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 160,
                height: 90,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    TubeThumb(url: card.thumbUrl, width: 160),
                    _Overlays(card: card),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    card.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    [
                      card.channel,
                      card.views,
                    ].whereType<String>().where((s) => s.isNotEmpty).join('\n'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One item of a horizontal row: a channel's round avatar, a short's upright picture, or a playlist's (or video's) picture.
class TubeRowItem extends StatelessWidget {
  const TubeRowItem({super.key, required this.card, required this.onTap});

  final TvCard card;
  final VoidCallback onTap;

  static const channelWidth = 88.0;
  static const shortWidth = 136.0;
  static const otherWidth = 220.0;

  /// The height a row of [cards] needs.
  static double rowHeight(List<TvCard> cards) {
    if (cards.any((c) => c.kind == TvKind.short)) {
      return shortWidth * 16 / 9 + 48;
    }
    if (cards.every((c) => c.kind == TvKind.channel)) return channelWidth + 44;
    return otherWidth * 9 / 16 + 64;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    final Widget child;
    switch (card.kind) {
      case TvKind.channel:
        child = SizedBox(
          width: channelWidth,
          child: Column(
            children: [
              Stack(
                children: [
                  ClipOval(
                    child: SizedBox.square(
                      dimension: channelWidth - 16,
                      child: TubeThumb(url: card.thumbUrl, width: channelWidth),
                    ),
                  ),
                  if (card.badges.contains('NEW_CONTENT'))
                    Positioned(
                      right: 2,
                      bottom: 2,
                      child: Container(
                        key: const ValueKey('tube-new-videos'),
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE53935),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: theme.colorScheme.surface,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                card.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: small,
              ),
            ],
          ),
        );
      case TvKind.short:
        child = SizedBox(
          width: shortWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: shortWidth,
                  height: shortWidth * 16 / 9,
                  child: TubeThumb(url: card.thumbUrl, width: shortWidth),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                card.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: small,
              ),
            ],
          ),
        );
      case _:
        child = SizedBox(
          width: otherWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: otherWidth,
                  height: otherWidth * 9 / 16,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      TubeThumb(url: card.thumbUrl, width: otherWidth),
                      _Overlays(card: card),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                card.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        );
    }
    return InkWell(
      key: ValueKey('tube-card-${card.id}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(padding: const EdgeInsets.all(4), child: child),
    );
  }
}

/// A titled horizontal row of [cards].
class TubeRow extends StatelessWidget {
  const TubeRow({
    super.key,
    required this.title,
    required this.cards,
    this.onEnd,
  });

  final String title;
  final List<TvCard> cards;

  /// Near the row's end: asks for more of it.
  final VoidCallback? onEnd;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (title.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      SizedBox(
        height: TubeRowItem.rowHeight(cards),
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          itemCount: cards.length,
          itemBuilder: (context, i) {
            if (i >= cards.length - 3) onEnd?.call();
            return TubeRowItem(
              card: cards[i],
              onTap: () => tubeOpen(context, cards[i]),
            );
          },
        ),
      ),
      const SizedBox(height: 8),
    ],
  );
}

class _Section {
  _Section(this.title, this.cards, this.more, this.moreFrom);

  final String title;
  final List<TvCard> cards;
  String? more;
  TvEndpoint moreFrom;

  /// Videos only: they go down the page one under the other; anything else is a row across.
  bool get vertical =>
      cards.every((c) => c.kind == TvKind.video || c.kind == TvKind.live);
}

/// A page of YouTube rows as a phone shows them: videos down the page at full width under their row's title, rows of
/// shorts, channels or playlists across. Near the end it asks [TvBackend.more] for the next rows, once per token: an
/// untitled answer adds to the row its token came from, titled ones come under the last.
class TubeFeed extends StatefulWidget {
  const TubeFeed({
    super.key,
    required this.shelves,
    this.header = const [],
    this.onRefresh,
  });

  final List<TvShelf> shelves;

  /// Slivers above the rows.
  final List<Widget> header;
  final Future<void> Function()? onRefresh;

  @override
  State<TubeFeed> createState() => _TubeFeedState();
}

class _TubeFeedState extends State<TubeFeed> {
  late List<_Section> _sections;
  final _used = <String>{};
  var _loading = false;
  var _generation = 0;

  @override
  void initState() {
    super.initState();
    _sections = _build(widget.shelves);
  }

  @override
  void didUpdateWidget(TubeFeed old) {
    super.didUpdateWidget(old);
    if (!identical(old.shelves, widget.shelves)) {
      _generation++;
      _used.clear();
      _loading = false;
      _sections = _build(widget.shelves);
    }
  }

  static List<_Section> _build(List<TvShelf> shelves) => [
    for (final s in shelves)
      if (s.cards.isNotEmpty)
        _Section(s.title, List.of(s.cards), s.more, s.moreFrom),
  ];

  /// The first token not used yet, from the top; [owner] limits it to that row (a row scrolled to its end).
  void _loadMore([_Section? owner]) {
    if (_loading) return;
    final from =
        owner ??
        _sections
            .where((s) => s.more != null && !_used.contains(s.more))
            .firstOrNull;
    final token = from?.more;
    if (from == null || token == null || _used.contains(token)) return;
    unawaited(_fetch(from, token));
  }

  Future<void> _fetch(_Section owner, String token) async {
    final tv = TubeScope.read(context).tv;
    final generation = _generation;
    _used.add(token);
    _loading = true;
    final List<TvShelf> shelves;
    try {
      shelves = await tv.more(token, owner.moreFrom);
    } on PlatformException {
      if (generation == _generation) {
        _used.remove(token);
        _loading = false;
      }
      return;
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      _loading = false;
      for (final s in shelves) {
        if (s.title.isEmpty) {
          owner.cards.addAll(s.cards);
          owner.more = s.more;
          owner.moreFrom = s.moreFrom;
        } else if (s.cards.isNotEmpty) {
          _sections.add(
            _Section(s.title, List.of(s.cards), s.more, s.moreFrom),
          );
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final items = <Widget Function(BuildContext)>[];
    for (final section in _sections) {
      if (section.vertical) {
        if (section.title.isNotEmpty) {
          items.add(
            (context) => Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: Text(
                section.title,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          );
        }
        for (final card in section.cards) {
          items.add(
            (context) =>
                TubeVideoCard(card: card, onTap: () => tubeOpen(context, card)),
          );
        }
      } else {
        items.add(
          (context) => TubeRow(
            title: section.title,
            cards: section.cards,
            onEnd: section.more == null ? null : () => _loadMore(section),
          ),
        );
      }
    }
    final scroll = CustomScrollView(
      slivers: [
        ...widget.header,
        SliverList.builder(
          itemCount: items.length,
          itemBuilder: (context, i) {
            if (i >= items.length - 4) {
              WidgetsBinding.instance.addPostFrameCallback((_) => _loadMore());
            }
            return items[i](context);
          },
        ),
        SliverToBoxAdapter(child: SizedBox(height: tubeBottomRoom(context))),
      ],
    );
    final refresh = widget.onRefresh;
    return refresh == null
        ? scroll
        : RefreshIndicator(onRefresh: refresh, child: scroll);
  }
}

/// The room at the bottom of a page that the mini player takes, when there is one.
double tubeBottomRoom(BuildContext context) =>
    TubeScope.of(context).player.card == null ? 16 : 80;

/// A page loaded from YouTube: a spinner, the message of a failure with Try again, or what [builder] makes of it.
class TubeLoader<T> extends StatefulWidget {
  const TubeLoader({super.key, required this.load, required this.builder});

  final Future<T> Function() load;
  final Widget Function(
    BuildContext context,
    T value,
    Future<void> Function() reload,
  )
  builder;

  @override
  State<TubeLoader<T>> createState() => _TubeLoaderState<T>();
}

class _TubeLoaderState<T> extends State<TubeLoader<T>> {
  late Future<T> _future = widget.load();

  Future<void> _reload() async {
    final next = widget.load();
    setState(() => _future = next);
    try {
      await next;
    } on Object {
      // Shown by the builder
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return TubeMessage(
          text: TubeMessage.errorText(snapshot.error),
          action: S.tryAgain,
          onAction: _reload,
          icon: Icons.wifi_off_rounded,
        );
      }
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      return widget.builder(context, snapshot.data as T, _reload);
    },
  );
}
