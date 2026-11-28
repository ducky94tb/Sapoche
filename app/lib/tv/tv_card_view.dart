import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../strings.dart';
import '../ui/widgets/motion.dart';
import '../ui/widgets/cached_cover.dart';
import 'tv_backend.dart';
import 'tv_focus.dart';
import 'tv_models.dart';

/// Named routes of the TV interface's navigator.
abstract final class TvRoutes {
  /// The channel page; the argument is the channel id.
  static const channel = '/tv/channel';

  /// The sign-in screen; it pops true when someone signed in.
  static const signIn = '/tv/sign-in';
}

/// Opens [card]: videos, shorts and live streams play full screen on the native player, a channel opens its page.
/// Playlists and pages are not shown yet (rows leave them out), so there is nothing to do for them.
Future<void> openCard(BuildContext context, TvBackend tv, TvCard card) async {
  switch (card.kind) {
    case TvKind.video || TvKind.short || TvKind.live:
      final messenger = ScaffoldMessenger.maybeOf(context);
      try {
        await tv.play(card);
      } on PlatformException {
        messenger?.showSnackBar(SnackBar(content: Text(S.tvPlayFailed)));
      }
    case TvKind.channel:
      await Navigator.of(context)
          .pushNamed(TvRoutes.channel, arguments: card.id);
    case TvKind.playlist || TvKind.page:
      break;
  }
}

/// One card of a row: a 16:9 picture with its badges, the title in 2 lines and who, how many, when in 1.
class TvCardView extends StatelessWidget {
  const TvCardView({
    super.key,
    required this.card,
    this.focusNode,
    this.onSelect,
    this.onKeyEvent,
    this.onFocusChange,
  });

  static const width = 280.0;
  static const _titleHeight = 40.0;
  static const _metaHeight = 18.0;

  /// Height of a card, from the top of the picture to the bottom of its last line.
  static const height = width * 9 / 16 + 8 + _titleHeight + 2 + _metaHeight;

  final TvCard card;
  final FocusNode? focusNode;
  final VoidCallback? onSelect;
  final FocusOnKeyEventCallback? onKeyEvent;
  final ValueChanged<bool>? onFocusChange;

  bool get _isLive =>
      card.kind == TvKind.live ||
      card.badges.any((b) => b.toLowerCase() == 'live');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meta = [
      card.channel,
      card.views,
      card.age,
    ].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
    return TvFocusable(
      focusNode: focusNode,
      onSelect: onSelect,
      onKeyEvent: onKeyEvent,
      onFocusChange: onFocusChange,
      builder: (context, focused) => SizedBox(
        width: width,
        child: AnimatedScale(
          scale: focused ? 1.08 : 1,
          duration: Motion.of(context, 120),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Picture(card: card, focused: focused, live: _isLive),
              const SizedBox(height: 8),
              SizedBox(
                height: _titleHeight,
                child: Text(
                  card.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              SizedBox(
                height: _metaHeight,
                child: Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Picture extends StatelessWidget {
  const _Picture({
    required this.card,
    required this.focused,
    required this.live,
  });

  final TvCard card;
  final bool focused;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final url = card.thumbUrl;
    final resume = card.resumePercent;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return AspectRatio(
      aspectRatio: 16 / 9,
      // The frame is only the outline; the card as a whole is scaled by the caller
      child: AnimatedContainer(
        duration: Motion.of(context, 120),
        clipBehavior: Clip.antiAlias,
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: focused ? scheme.primary : Colors.transparent,
            width: 3,
          ),
        ),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (url != null && url.isNotEmpty)
              Image(
                // Decoded at the size it is shown, not at the size YouTube sends
                image: ResizeImage.resizeIfNeeded(
                  (TvCardView.width * dpr).round(),
                  null,
                  CachedCover(url),
                ),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            if (live)
              Positioned(
                left: 8,
                bottom: 8,
                child: _Badge(S.tvLive, color: const Color(0xFFD32F2F)),
              )
            else if (card.duration != null && card.duration!.isNotEmpty)
              Positioned(
                right: 8,
                bottom: 8,
                child: _Badge(card.duration!, color: const Color(0xCC000000)),
              ),
            if (resume != null && resume > 0)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SizedBox(
                  height: 4,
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
              ),
          ],
        ),
      ),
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
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}
