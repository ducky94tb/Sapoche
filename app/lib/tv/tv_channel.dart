import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../strings.dart';
import '../ui/widgets/cached_cover.dart';
import 'tv_backend.dart';
import 'tv_card_view.dart';
import 'tv_focus.dart';
import 'tv_home.dart';
import 'tv_models.dart';
import 'tv_row.dart';

/// A channel's page: its banner, avatar, name and handle above its rows. A pushed route: Back leaves it, once per
/// press, and focus is always somewhere (the first card, or the button of a message).
class TvChannelScreen extends StatefulWidget {
  const TvChannelScreen({super.key, required this.tv, required this.channelId});

  final TvBackend tv;
  final String channelId;

  @override
  State<TvChannelScreen> createState() => _TvChannelScreenState();
}

class _TvChannelScreenState extends State<TvChannelScreen> {
  late Future<TvChannelPage> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.tv.channel(widget.channelId);
  }

  void _retry() {
    final future = widget.tv.channel(widget.channelId);
    setState(() {
      _future = future;
    });
  }

  void _leave() => Navigator.of(context).maybePop();

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!isBackKey(event.logicalKey)) return KeyEventResult.ignored;
    // One press acts once: its repeats and its release are consumed so that the system does not act on them
    if (event is KeyDownEvent) _leave();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
    onKeyEvent: _onKey,
    child: Scaffold(
      body: FutureBuilder<TvChannelPage>(
        future: _future,
        builder: (context, snapshot) {
          final error = snapshot.error;
          if (error != null) {
            return TvMessage(
              text: error is PlatformException && error.code == 'network'
                  ? S.tvNoConnection
                  : S.tvLoadFailed,
              action: S.tryAgain,
              onAction: _retry,
              autofocus: true,
            );
          }
          final page = snapshot.data;
          if (page == null) {
            // Holds focus while the page loads, so that Back works from the first moment
            return const Focus(
              autofocus: true,
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (!tvHasCards(page.shelves)) {
            return Column(
              children: [
                _Header(page: page),
                Expanded(
                  child: TvMessage(
                    text: S.tvNoResults,
                    action: S.tvBack,
                    onAction: _leave,
                    autofocus: true,
                  ),
                ),
              ],
            );
          }
          return TvRows(
            shelves: page.shelves,
            tv: widget.tv,
            onOpen: (card) => openCard(context, widget.tv, card),
            header: _Header(page: page),
          );
        },
      ),
    ),
  );
}

/// The banner faded into the background, with the avatar, the name and the handle over its lower part.
class _Header extends StatelessWidget {
  const _Header({required this.page});

  final TvChannelPage page;

  static const _bannerHeight = 200.0;
  static const _avatar = 96.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final banner = page.bannerUrl;
    final avatar = page.avatarUrl;
    return SizedBox(
      height: _bannerHeight + 24,
      child: Stack(
        children: [
          if (banner != null)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: _bannerHeight,
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (rect) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.black, Colors.transparent],
                ).createShader(rect),
                child: Image(
                  key: const ValueKey('tv-channel-banner'),
                  image: ResizeImage.resizeIfNeeded(
                    (MediaQuery.sizeOf(context).width * dpr).round(),
                    null,
                    CachedCover(banner),
                  ),
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
          Positioned(
            left: 32,
            right: 32,
            bottom: 0,
            child: Row(
              children: [
                ClipOval(
                  child: SizedBox(
                    width: _avatar,
                    height: _avatar,
                    child: ColoredBox(
                      color: theme.colorScheme.surfaceContainerHigh,
                      child: avatar == null
                          ? Icon(
                              Icons.person_rounded,
                              size: 48,
                              color: theme.colorScheme.onSurfaceVariant,
                            )
                          : Image(
                              image: ResizeImage.resizeIfNeeded(
                                (_avatar * dpr).round(),
                                null,
                                CachedCover(avatar),
                              ),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.shrink(),
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: 24),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        page.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.headlineMedium,
                      ),
                      if (page.handle != null)
                        Text(
                          page.handle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
