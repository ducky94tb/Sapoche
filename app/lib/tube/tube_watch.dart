import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';

import '../strings.dart';
import '../tv/tv_models.dart';
import 'tube_gestures.dart';
import 'tube_player.dart';
import 'tube_widgets.dart';

/// The height of the mini player.
const tubeMiniHeight = 64.0;

/// The video's sheet over the whole shell: the watch page (the picture on top, its details and the related videos under
/// it), shrunk to a mini player above the bottom bar, or full screen. Its place follows the finger and settles by
/// distance and speed (see [TubeGestures]). [bottomBar] is the height the bottom bar takes, which the mini player sits on.
class TubeWatchSheet extends StatefulWidget {
  const TubeWatchSheet({
    super.key,
    required this.bottomBar,
    required this.openInTab,
  });

  final double bottomBar;

  /// Opens a channel, playlist or page in the tab on screen, the sheet shrunk out of its way.
  final void Function(TvCard card) openInTab;

  @override
  State<TubeWatchSheet> createState() => _TubeWatchSheetState();
}

class _TubeWatchSheetState extends State<TubeWatchSheet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _expansion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    value: 1,
  );
  TubeController? _player;
  bool _wasExpanded = true;

  /// The mini player moved aside by a finger, on its way to being closed.
  double _miniDx = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final player = TubeScope.of(context).player;
    if (!identical(player, _player)) {
      _player?.removeListener(_follow);
      _player = player..addListener(_follow);
      _wasExpanded = player.expanded;
      _expansion.value = player.expanded ? 1 : 0;
    }
  }

  @override
  void dispose() {
    _player?.removeListener(_follow);
    _expansion.dispose();
    super.dispose();
  }

  /// The controller opened or shrank the sheet (a card touched, Back): the sheet moves there.
  void _follow() {
    final player = _player!;
    if (player.expanded != _wasExpanded) {
      _wasExpanded = player.expanded;
      unawaited(
        _expansion.animateTo(
          player.expanded ? 1 : 0,
          curve: Curves.easeOutCubic,
        ),
      );
    }
    if (player.card == null) _miniDx = 0;
    setState(() {});
  }

  double _travel(Size screen) =>
      screen.height - widget.bottomBar - tubeMiniHeight;

  void _dragSheet(double dy, Size screen) {
    _expansion.value = (_expansion.value - dy / _travel(screen)).clamp(
      0.0,
      1.0,
    );
  }

  void _releaseSheet(double velocityDown) {
    final open = TubeGestures.settleExpanded(_expansion.value, velocityDown);
    final player = _player!;
    if (open == player.expanded) {
      unawaited(_expansion.animateTo(open ? 1 : 0, curve: Curves.easeOutCubic));
    } else {
      open ? player.expand() : player.minimize();
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = _player!;
    final card = player.card;
    if (card == null) return const SizedBox.shrink();
    if (player.fullScreen) {
      // On a Material of its own, as the page under it is not there: its texts take the theme's style
      return Positioned.fill(
        child: Material(
          color: Colors.black,
          child: _Picture(player: player, fullScreen: true),
        ),
      );
    }
    final screen = MediaQuery.sizeOf(context);
    final top = MediaQuery.paddingOf(context).top;
    return AnimatedBuilder(
      animation: _expansion,
      builder: (context, _) {
        final t = _expansion.value;
        final travel = _travel(screen);
        final sheetTop = (1 - t) * travel;
        final pictureHeight = screen.width * 9 / 16;
        final videoW = lerpDouble(tubeMiniHeight * 16 / 9, screen.width, t)!;
        final videoH = lerpDouble(tubeMiniHeight, pictureHeight, t)!;
        final videoTop = t * top;
        final scheme = Theme.of(context).colorScheme;
        return Positioned(
          left: _miniDx,
          right: -_miniDx,
          top: sheetTop,
          height: screen.height - sheetTop - (1 - t) * widget.bottomBar,
          child: Material(
            color: scheme.surface,
            elevation: t < 1 ? 8 : 0,
            child: Stack(
              children: [
                // The page under the picture, fading in as the sheet opens
                if (t > 0.3)
                  Positioned(
                    key: const ValueKey('tube-details-slot'),
                    left: 0,
                    right: 0,
                    top: videoTop + videoH,
                    bottom: 0,
                    child: Opacity(
                      opacity: ((t - 0.5) * 2).clamp(0.0, 1.0),
                      child: _Details(
                        player: player,
                        openInTab: widget.openInTab,
                      ),
                    ),
                  ),
                if (t < 1)
                  Positioned(
                    key: const ValueKey('tube-mini-slot'),
                    left: videoW,
                    right: 0,
                    top: 0,
                    height: tubeMiniHeight,
                    child: Opacity(
                      opacity: (1 - t * 3).clamp(0.0, 1.0),
                      child: _MiniBar(
                        player: player,
                        onTap: player.expand,
                        onDrag: (d) => _dragSheet(d, screen),
                        onRelease: _releaseSheet,
                        onSide: (dx) => setState(() => _miniDx += dx),
                        onSideEnd: (v) {
                          if (_miniDx.abs() > screen.width * 0.35 ||
                              v.abs() > TubeGestures.fling) {
                            unawaited(player.close());
                          } else {
                            setState(() => _miniDx = 0);
                          }
                        },
                      ),
                    ),
                  ),
                if (t > 0)
                  Positioned(
                    key: const ValueKey('tube-status-slot'),
                    left: 0,
                    right: 0,
                    top: 0,
                    height: videoTop,
                    child: const ColoredBox(color: Colors.black),
                  ),
                Positioned(
                  // Keyed: the parts that come and go before it must not take its place (and its drag) from it
                  key: const ValueKey('tube-picture-slot'),

                  left: 0,
                  top: videoTop,
                  width: videoW,
                  height: videoH,
                  // One widget at every size, so that a drag that moves the sheet goes on while it shrinks or grows
                  child: _Picture(
                    player: player,
                    fullScreen: false,
                    small: t < 0.98,
                    onSmallTap: player.expand,
                    onSheetDrag: (dy, end, velocity) =>
                        end ? _releaseSheet(velocity) : _dragSheet(dy, screen),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The mini player's words and buttons, beside its picture: the title and channel, play or pause, close. A drag up or
/// down moves the sheet; sideways it moves the mini player toward being closed.
class _MiniBar extends StatelessWidget {
  const _MiniBar({
    required this.player,
    required this.onTap,
    required this.onDrag,
    required this.onRelease,
    required this.onSide,
    required this.onSideEnd,
  });

  final TubeController player;
  final VoidCallback onTap;
  final ValueChanged<double> onDrag;
  final ValueChanged<double> onRelease;
  final ValueChanged<double> onSide;
  final ValueChanged<double> onSideEnd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final card = player.card!;
    return GestureDetector(
      key: const ValueKey('tube-mini'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onVerticalDragUpdate: (d) => onDrag(d.delta.dy),
      onVerticalDragEnd: (d) => onRelease(d.velocity.pixelsPerSecond.dy),
      onHorizontalDragUpdate: (d) => onSide(d.delta.dx),
      onHorizontalDragEnd: (d) => onSideEnd(d.velocity.pixelsPerSecond.dx),
      child: Row(
        children: [
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  card.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium,
                ),
                if (card.channel != null)
                  Text(
                    card.channel!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            key: const ValueKey('tube-mini-play'),
            icon: Icon(
              player.state.playing
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
            ),
            onPressed: player.toggle,
          ),
          IconButton(
            key: const ValueKey('tube-mini-close'),
            tooltip: S.tubeClose,
            icon: const Icon(Icons.close_rounded),
            onPressed: player.close,
          ),
        ],
      ),
    );
  }
}

/// The picture with its controls and every gesture on it. Upright: a drag down moves the sheet toward the mini player
/// ([onSheetDrag]), up asks for full screen, sideways seeks. Full screen: the left third's drags set the brightness, the
/// right third's the volume, a drag down the middle leaves full screen, sideways seeks. Taps everywhere: one shows or
/// hides the controls, two on a side seek 10 s (more taps in a row, more), two in the middle pause or play.
class _Picture extends StatefulWidget {
  const _Picture({
    required this.player,
    required this.fullScreen,
    this.onSheetDrag,
    this.small = false,
    this.onSmallTap,
  });

  final TubeController player;
  final bool fullScreen;

  /// The sheet is (on its way to) the mini player: a tap opens it, any vertical drag moves it, nothing shows over it.
  final bool small;
  final VoidCallback? onSmallTap;

  /// The sheet's own drag: how far down this time, and at the end (true) the speed it was let go at.
  final void Function(double dy, bool end, double velocity)? onSheetDrag;

  @override
  State<_Picture> createState() => _PictureState();
}

class _PictureState extends State<_Picture> {
  final _taps = TubeTaps();
  var _controls = false;
  Timer? _hide;

  // The drag under way
  Offset _start = Offset.zero;
  Offset _moved = Offset.zero;
  var _drag = TubeDrag.none;
  double _levelStart = 0;
  double? _level;
  Duration? _seekTo;

  // The label of taps in a row on a side
  TubeSide? _streakSide;
  Duration _streak = Duration.zero;
  Timer? _streakHide;

  @override
  void dispose() {
    _hide?.cancel();
    _streakHide?.cancel();
    super.dispose();
  }

  TubeController get _player => widget.player;

  void _showControls(bool shown) {
    _hide?.cancel();
    setState(() => _controls = shown);
    if (shown && _player.state.playing) {
      _hide = Timer(
        const Duration(seconds: 3),
        () => mounted ? setState(() => _controls = false) : null,
      );
    }
  }

  void _onTapUp(TapUpDetails d, Size size) {
    if (widget.small) return widget.onSmallTap?.call();
    final now = DateTime.now().millisecondsSinceEpoch;
    switch (_taps.up(TubeTaps.side(d.localPosition.dx, size.width), now)) {
      case TubeTapWait():
        Timer(TubeTaps.doubleTap, () {
          if (mounted &&
              _taps.singleTap(DateTime.now().millisecondsSinceEpoch)) {
            _showControls(!_controls);
          }
        });
      case TubeTapToggle():
        unawaited(_player.toggle());
        _showControls(true);
      case TubeTapSeek(:final by, :final streak):
        unawaited(_player.seekBy(by));
        _streakHide?.cancel();
        setState(() {
          _streakSide = by.isNegative ? TubeSide.left : TubeSide.right;
          _streak = by.isNegative ? -streak : streak;
        });
        _streakHide = Timer(
          const Duration(milliseconds: 800),
          () => mounted ? setState(() => _streakSide = null) : null,
        );
    }
  }

  /// A drag that began on the small picture stays the sheet's, even once the sheet has grown under it.
  var _sheetDrag = false;

  void _onPanStart(DragStartDetails d) {
    _start = d.localPosition;
    _moved = Offset.zero;
    _drag = TubeDrag.none;
    _sheetDrag = widget.small;
  }

  Future<void> _onPanUpdate(DragUpdateDetails d, Size size) async {
    _moved += d.delta;
    if (_drag == TubeDrag.none) {
      _drag = TubeGestures.classify(
        fullScreen: widget.fullScreen,
        start: _start,
        area: size,
        moved: _moved,
      );
      // Smaller than the page, the picture is the sheet's handle: up or down moves it, sideways nothing
      if (widget.small || _sheetDrag) {
        _drag = switch (_drag) {
          TubeDrag.minimize || TubeDrag.fullScreen => TubeDrag.minimize,
          _ => TubeDrag.none,
        };
        if (_drag == TubeDrag.none) return;
      }
      if (_drag == TubeDrag.brightness) {
        _levelStart = await _player.port.brightness();
      }
      if (_drag == TubeDrag.volume) _levelStart = await _player.port.volume();
      if (_drag == TubeDrag.minimize) {
        widget.onSheetDrag?.call(_moved.dy, false, 0);
      }
      return;
    }
    switch (_drag) {
      case TubeDrag.minimize:
        widget.onSheetDrag?.call(d.delta.dy, false, 0);
      case TubeDrag.seek:
        setState(() {
          _seekTo = TubeGestures.seekTarget(
            position: _player.state.position,
            duration: _player.state.duration,
            dx: _moved.dx,
            width: size.width,
          );
        });
      case TubeDrag.brightness || TubeDrag.volume:
        final value = TubeGestures.level(
          start: _levelStart,
          dy: _moved.dy,
          height: size.height,
        );
        setState(() => _level = value);
        unawaited(
          _drag == TubeDrag.brightness
              ? _player.port.setBrightness(value)
              : _player.port.setVolume(value),
        );
      case _:
        break;
    }
  }

  void _onPanEnd(DragEndDetails d) {
    switch (_drag) {
      case TubeDrag.minimize:
        widget.onSheetDrag?.call(0, true, d.velocity.pixelsPerSecond.dy);
      case TubeDrag.fullScreen:
        if (_moved.dy < -40) _player.setFullScreen(true);
      case TubeDrag.exitFullScreen:
        if (_moved.dy > 40) _player.setFullScreen(false);
      case TubeDrag.seek:
        final target = _seekTo;
        if (target != null) unawaited(_player.seekTo(target));
      case _:
        break;
    }
    setState(() {
      _drag = TubeDrag.none;
      _seekTo = null;
      _level = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    final state = player.state;
    final texture = player.texture;
    final picture = ColoredBox(
      color: Colors.black,
      child: Center(
        child: texture == null || state.width == 0
            ? null
            : AspectRatio(
                aspectRatio: state.aspectRatio,
                child: Texture(textureId: texture),
              ),
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        return GestureDetector(
          key: const ValueKey('tube-picture'),
          behavior: HitTestBehavior.opaque,
          // The drag counts from where the finger went down, so that the first pixels move the time too
          dragStartBehavior: DragStartBehavior.down,
          onTapUp: (d) => _onTapUp(d, size),
          onPanStart: _onPanStart,
          onPanUpdate: (d) => _onPanUpdate(d, size),
          onPanEnd: _onPanEnd,
          child: Stack(
            fit: StackFit.expand,
            children: [
              picture,
              if (!widget.small) ...[
                if (state.buffering && state.error == null && !state.embed)
                  const Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  ),
                if (state.error != null) _Notice(text: state.error!),
                if (state.embed)
                  _Notice(
                    text: S.tubeEmbedded,
                    action: S.tubePlayInYoutube,
                    onAction: () => player.port.openEmbedded(
                      videoId: player.card!.id,
                      title: player.card!.title,
                      start: state.position,
                    ),
                  ),
                if (_streakSide != null)
                  Align(
                    alignment: _streakSide == TubeSide.left
                        ? const Alignment(-0.7, 0)
                        : const Alignment(0.7, 0),
                    child: _Pill(text: S.tubeSeekBy(_streak.inSeconds)),
                  ),
                if (_seekTo != null)
                  Center(
                    child: _Pill(
                      text:
                          '${tubeClock(_seekTo!)} / ${tubeClock(state.duration)}',
                      key: const ValueKey('tube-seek-preview'),
                    ),
                  ),
                if (_level != null)
                  Center(
                    child: _Pill(
                      key: const ValueKey('tube-level'),
                      text:
                          '${_drag == TubeDrag.brightness ? S.tubeBrightness : S.tubeVolume} ${(_level! * 100).round()}%',
                      icon: _drag == TubeDrag.brightness
                          ? Icons.brightness_6_rounded
                          : Icons.volume_up_rounded,
                    ),
                  ),
                if (_controls)
                  _Controls(
                    player: player,
                    fullScreen: widget.fullScreen,
                    onAny: () => _showControls(true),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white),
          ),
          if (action != null) ...[
            const SizedBox(height: 12),
            FilledButton(onPressed: onAction, child: Text(action!)),
          ],
        ],
      ),
    ),
  );
}

class _Pill extends StatelessWidget {
  const _Pill({super.key, required this.text, this.icon});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xB3000000),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, color: Colors.white, size: 18),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// The controls over the picture: play or pause in the middle, the time and a bar to move in the video at the bottom,
/// full screen in and out, and upright a button to shrink the player.
class _Controls extends StatelessWidget {
  const _Controls({
    required this.player,
    required this.fullScreen,
    required this.onAny,
  });

  final TubeController player;
  final bool fullScreen;

  /// Any control touched: they stay a while longer.
  final VoidCallback onAny;

  @override
  Widget build(BuildContext context) {
    final state = player.state;
    final duration = state.duration;
    final total = duration.inMilliseconds;
    return ColoredBox(
      color: const Color(0x66000000),
      child: Stack(
        children: [
          if (!fullScreen)
            Positioned(
              left: 4,
              top: 4,
              child: IconButton(
                key: const ValueKey('tube-minimize'),
                color: Colors.white,
                icon: const Icon(Icons.keyboard_arrow_down_rounded),
                onPressed: player.minimize,
              ),
            )
          else
            Positioned(
              left: 16,
              right: 16,
              top: 12,
              child: Text(
                player.card?.title ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          Center(
            child: IconButton(
              key: const ValueKey('tube-play'),
              iconSize: 56,
              color: Colors.white,
              icon: Icon(
                state.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              ),
              onPressed: () {
                unawaited(player.toggle());
                onAny();
              },
            ),
          ),
          Positioned(
            left: 12,
            right: 4,
            bottom: 0,
            child: Row(
              children: [
                Text(
                  '${tubeClock(state.position)} / ${tubeClock(duration)}',
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
                Expanded(
                  child: Slider(
                    key: const ValueKey('tube-slider'),
                    value: total <= 0
                        ? 0
                        : state.position.inMilliseconds
                              .clamp(0, total)
                              .toDouble(),
                    max: total <= 0 ? 1 : total.toDouble(),
                    onChanged: total <= 0
                        ? null
                        : (v) {
                            unawaited(
                              player.seekTo(Duration(milliseconds: v.round())),
                            );
                            onAny();
                          },
                  ),
                ),
                IconButton(
                  key: const ValueKey('tube-full-screen'),
                  tooltip: fullScreen ? S.tubeExitFullScreen : S.tubeFullScreen,
                  color: Colors.white,
                  icon: Icon(
                    fullScreen
                        ? Icons.fullscreen_exit_rounded
                        : Icons.fullscreen_rounded,
                  ),
                  onPressed: () => player.setFullScreen(!fullScreen),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Under the picture: the title, channel and date, then the related videos.
class _Details extends StatelessWidget {
  const _Details({required this.player, required this.openInTab});

  final TubeController player;
  final void Function(TvCard card) openInTab;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final card = player.card!;
    final watch = player.watch;
    final related = [
      for (final shelf in watch?.related ?? const <TvShelf>[])
        for (final c in shelf.cards)
          if (c.id != card.id) c,
    ];
    void open(TvCard c) =>
        c.kind == TvKind.video ||
            c.kind == TvKind.short ||
            c.kind == TvKind.live
        ? unawaited(player.open(c))
        : openInTab(c);
    return ListView.builder(
      key: ValueKey('tube-details-${card.id}'),
      padding: EdgeInsets.only(
        bottom: MediaQuery.paddingOf(context).bottom + 16,
      ),
      itemCount: related.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          final channel = watch?.channel ?? card.channel;
          final channelId = watch?.channelId ?? card.channelId;
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  watch?.title.isNotEmpty == true ? watch!.title : card.title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  [
                    card.views,
                    watch?.date ?? card.age,
                  ].whereType<String>().where((s) => s.isNotEmpty).join(' · '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (channel != null) ...[
                  const SizedBox(height: 8),
                  ActionChip(
                    key: const ValueKey('tube-watch-channel'),
                    avatar: const Icon(Icons.account_circle_rounded),
                    label: Text(channel),
                    onPressed: channelId == null
                        ? null
                        : () => openInTab(
                            TvCard(
                              kind: TvKind.channel,
                              id: channelId,
                              title: channel,
                            ),
                          ),
                  ),
                ],
                if (related.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    S.tubeUpNext,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          );
        }
        final c = related[i - 1];
        return TubeCompactCard(card: c, onTap: () => open(c));
      },
    );
  }
}
