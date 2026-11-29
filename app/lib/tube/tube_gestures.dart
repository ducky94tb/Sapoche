import 'dart:math' as math;
import 'dart:ui';

/// What a drag on the picture does, decided once when it has moved past the touch slop.
enum TubeDrag {
  none,
  minimize,
  fullScreen,
  exitFullScreen,
  brightness,
  volume,
  seek,
}

/// The rules of the player's swipes, apart from the widgets that see them.
abstract final class TubeGestures {
  /// How far a finger moves before a drag is told from a tap.
  static const slop = 12.0;

  /// A sideways drag across the whole picture moves this far in the video (or the whole video when it is shorter).
  static const seekSpan = Duration(seconds: 90);

  /// The share of the picture's height a vertical drag takes to go through the whole of a level.
  static const levelSpan = 0.8;

  /// A fling of the sheet faster than this (logical px a second) decides where it goes, whatever its place.
  static const fling = 700.0;

  /// What a drag that started at [start] on a picture [area] large and has [moved] so far is. Upright: down shrinks the
  /// player, up makes it full screen, sideways seeks. Full screen: up and down on the left third set the brightness, on
  /// the right third the volume, down in the middle leaves full screen; sideways seeks.
  static TubeDrag classify({
    required bool fullScreen,
    required Offset start,
    required Size area,
    required Offset moved,
  }) {
    if (moved.distance < slop) return TubeDrag.none;
    final vertical = moved.dy.abs() > moved.dx.abs();
    if (!vertical) return TubeDrag.seek;
    if (!fullScreen) {
      return moved.dy > 0 ? TubeDrag.minimize : TubeDrag.fullScreen;
    }
    final third = area.width / 3;
    if (start.dx < third) return TubeDrag.brightness;
    if (start.dx > 2 * third) return TubeDrag.volume;
    return moved.dy > 0 ? TubeDrag.exitFullScreen : TubeDrag.none;
  }

  /// Where a sideways drag of [dx] on a picture [width] wide takes a video at [position] of [duration], inside the
  /// video. A video of unknown length stays where it is.
  static Duration seekTarget({
    required Duration position,
    required Duration duration,
    required double dx,
    required double width,
  }) {
    if (duration <= Duration.zero || width <= 0) return position;
    final span = duration < seekSpan ? duration : seekSpan;
    final ms = position.inMilliseconds + dx / width * span.inMilliseconds;
    return Duration(milliseconds: ms.round().clamp(0, duration.inMilliseconds));
  }

  /// A level (brightness, volume) from [start] after a vertical drag of [dy] (down is positive) on a picture [height]
  /// tall: up raises it, and [levelSpan] of the height goes through all of it.
  static double level({
    required double start,
    required double dy,
    required double height,
  }) {
    if (height <= 0) return start;
    return (start - dy / (height * levelSpan)).clamp(0.0, 1.0);
  }

  /// Whether the sheet, let go at [expansion] (0 the mini player, 1 the page) moving at [velocityDown] (logical px a
  /// second, down positive), opens to the page: a fling decides, else the nearer end.
  static bool settleExpanded(double expansion, double velocityDown) {
    if (velocityDown > fling) return false;
    if (velocityDown < -fling) return true;
    return expansion >= 0.5;
  }
}

/// Where on the picture a tap fell.
enum TubeSide { left, middle, right }

/// What a tap that just ended does.
sealed class TubeTap {
  const TubeTap();
}

/// Nothing yet: [TubeTaps.singleTap] says, a double-tap time later, whether it stayed alone.
class TubeTapWait extends TubeTap {
  const TubeTapWait();
}

/// Pause or play.
class TubeTapToggle extends TubeTap {
  const TubeTapToggle();
}

/// Seek [by]; [streak] is how far the taps in a row have seeked so far, for the label on that side.
class TubeTapSeek extends TubeTap {
  const TubeTapSeek(this.by, this.streak);

  final Duration by;
  final Duration streak;
}

/// Taps on the picture, told one at a time as they end, by the TV player's rules (TvTaps): one tap alone shows or hides
/// the controls; two quick ones seek 10 s on a side or pause in the middle; after a double tap on a side, every tap there
/// within [streakWindow] of the last seeks 10 s more.
class TubeTaps {
  static const seekStep = Duration(seconds: 10);
  static const doubleTap = Duration(milliseconds: 300);
  static const streakWindow = Duration(milliseconds: 700);

  TubeSide? _pending;
  var _pendingAt = 0;
  TubeSide? _streakSide;
  var _streakLast = 0;
  var _streak = Duration.zero;

  /// The side of a picture [width] wide that [x] falls in; the middle when there is no width.
  static TubeSide side(double x, double width) {
    if (width <= 0) return TubeSide.middle;
    if (x < width / 3) return TubeSide.left;
    if (x > width * 2 / 3) return TubeSide.right;
    return TubeSide.middle;
  }

  /// A tap on [side] ended at [nowMs].
  TubeTap up(TubeSide side, int nowMs) {
    if (_streakSide == side &&
        nowMs - _streakLast <= streakWindow.inMilliseconds) {
      _streakLast = nowMs;
      _streak += seekStep;
      return TubeTapSeek(_seek(side), _streak);
    }
    _streakSide = null;
    if (_pending != null && nowMs - _pendingAt <= doubleTap.inMilliseconds) {
      _pending = null;
      if (side == TubeSide.middle) return const TubeTapToggle();
      _streakSide = side;
      _streakLast = nowMs;
      _streak = seekStep;
      return TubeTapSeek(_seek(side), _streak);
    }
    _pending = side;
    _pendingAt = nowMs;
    return const TubeTapWait();
  }

  /// Asked [doubleTap] after a [TubeTapWait]: true once when that tap stayed alone.
  bool singleTap(int nowMs) {
    if (_pending == null || nowMs - _pendingAt < doubleTap.inMilliseconds) {
      return false;
    }
    _pending = null;
    return true;
  }

  static Duration _seek(TubeSide side) =>
      side == TubeSide.left ? -seekStep : seekStep;
}

/// `1:05`, `1:02:03`.
String tubeClock(Duration d) {
  final s = math.max(0, d.inSeconds);
  final h = s ~/ 3600;
  final m = s % 3600 ~/ 60;
  final sec = (s % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$sec' : '$m:$sec';
}
