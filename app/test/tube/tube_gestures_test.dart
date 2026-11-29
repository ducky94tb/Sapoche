import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/tube/tube_gestures.dart';

void main() {
  const upright = Size(400, 225);
  const wide = Size(800, 400);

  group('what a drag on the picture is', () {
    TubeDrag kind(Offset start, Offset moved, {bool full = false}) =>
        TubeGestures.classify(
          fullScreen: full,
          start: start,
          area: full ? wide : upright,
          moved: moved,
        );

    test('nothing until it has moved past the touch slop', () {
      expect(kind(const Offset(200, 100), const Offset(0, 5)), TubeDrag.none);
      expect(kind(const Offset(200, 100), const Offset(5, -5)), TubeDrag.none);
    });

    test(
      'upright, down shrinks the player, up goes full screen, sideways seeks',
      () {
        expect(
          kind(const Offset(200, 100), const Offset(3, 30)),
          TubeDrag.minimize,
        );
        expect(
          kind(const Offset(20, 100), const Offset(-3, -30)),
          TubeDrag.fullScreen,
        );
        expect(
          kind(const Offset(200, 100), const Offset(30, 4)),
          TubeDrag.seek,
        );
      },
    );

    test('full screen, the left third is brightness, the right third volume, the middle leaves on a swipe down', () {
      expect(
        kind(const Offset(100, 200), const Offset(2, -30), full: true),
        TubeDrag.brightness,
      );
      expect(
        kind(const Offset(100, 200), const Offset(2, 30), full: true),
        TubeDrag.brightness,
      );
      expect(
        kind(const Offset(700, 200), const Offset(2, 30), full: true),
        TubeDrag.volume,
      );
      expect(
        kind(const Offset(400, 200), const Offset(2, 30), full: true),
        TubeDrag.exitFullScreen,
      );
      expect(
        kind(const Offset(400, 200), const Offset(2, -30), full: true),
        TubeDrag.none,
      );
      expect(
        kind(const Offset(400, 200), const Offset(-40, 3), full: true),
        TubeDrag.seek,
      );
    });
  });

  group('how far a drag moves', () {
    test('a sideways drag across the whole picture moves 90 s, or the video when it is shorter', () {
      expect(
        TubeGestures.seekTarget(
          position: const Duration(minutes: 5),
          duration: const Duration(minutes: 20),
          dx: 400,
          width: 400,
        ),
        const Duration(minutes: 6, seconds: 30),
      );
      expect(
        TubeGestures.seekTarget(
          position: const Duration(seconds: 10),
          duration: const Duration(seconds: 40),
          dx: 200,
          width: 400,
        ),
        const Duration(seconds: 30),
      );
    });

    test('a seek stays inside the video', () {
      expect(
        TubeGestures.seekTarget(
          position: const Duration(seconds: 5),
          duration: const Duration(minutes: 3),
          dx: -400,
          width: 400,
        ),
        Duration.zero,
      );
      expect(
        TubeGestures.seekTarget(
          position: const Duration(seconds: 170),
          duration: const Duration(minutes: 3),
          dx: 400,
          width: 400,
        ),
        const Duration(minutes: 3),
      );
    });

    test('an unknown length does not seek past where it is going', () {
      expect(
        TubeGestures.seekTarget(
          position: const Duration(seconds: 50),
          duration: Duration.zero,
          dx: 400,
          width: 400,
        ),
        const Duration(seconds: 50),
      );
    });

    test('a level goes up as the finger goes up: most of the height is the whole range, kept within 0 and 1', () {
      expect(
        TubeGestures.level(start: 0.5, dy: -160, height: 400),
        closeTo(1.0, 1e-9),
      );
      expect(
        TubeGestures.level(start: 0.5, dy: 80, height: 400),
        closeTo(0.25, 1e-9),
      );
      expect(TubeGestures.level(start: 0.9, dy: -400, height: 400), 1.0);
      expect(TubeGestures.level(start: 0.1, dy: 400, height: 400), 0.0);
    });
  });

  group('where the sheet settles', () {
    test('a fling decides, else the nearer end', () {
      expect(TubeGestures.settleExpanded(0.9, 1200), isFalse);
      expect(TubeGestures.settleExpanded(0.1, -1200), isTrue);
      expect(TubeGestures.settleExpanded(0.6, 0), isTrue);
      expect(TubeGestures.settleExpanded(0.4, 100), isFalse);
    });
  });

  group('taps on the picture', () {
    test(
      'one tap alone is a single tap, told once its double-tap time is over',
      () {
        final taps = TubeTaps();
        expect(taps.up(TubeSide.middle, 0), isA<TubeTapWait>());
        expect(taps.singleTap(100), isFalse);
        expect(taps.singleTap(TubeTaps.doubleTap.inMilliseconds), isTrue);
        expect(taps.singleTap(1000), isFalse);
      },
    );

    test('two quick taps in the middle pause or play', () {
      final taps = TubeTaps();
      taps.up(TubeSide.middle, 0);
      final tap = taps.up(TubeSide.middle, 200);
      expect(tap, isA<TubeTapToggle>());
      expect(taps.singleTap(600), isFalse);
    });

    test('two quick taps on a side seek 10 s, and every tap after within the streak 10 s more', () {
      final taps = TubeTaps();
      taps.up(TubeSide.right, 0);
      final first = taps.up(TubeSide.right, 200) as TubeTapSeek;
      expect(first.by, const Duration(seconds: 10));
      expect(first.streak, const Duration(seconds: 10));
      final second = taps.up(TubeSide.right, 600) as TubeTapSeek;
      expect(second.by, const Duration(seconds: 10));
      expect(second.streak, const Duration(seconds: 20));
      // Too late: a new tap that waits
      expect(taps.up(TubeSide.right, 2000), isA<TubeTapWait>());
      taps.up(TubeSide.left, 5000);
      final back = taps.up(TubeSide.left, 5100) as TubeTapSeek;
      expect(back.by, const Duration(seconds: -10));
    });

    test('the side of a tap is its third of the width', () {
      expect(TubeTaps.side(10, 300), TubeSide.left);
      expect(TubeTaps.side(150, 300), TubeSide.middle);
      expect(TubeTaps.side(290, 300), TubeSide.right);
      expect(TubeTaps.side(10, 0), TubeSide.middle);
    });
  });
}
