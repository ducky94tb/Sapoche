import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sapoche/data/app_settings.dart';
import 'package:sapoche/data/update_controller.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/tube/tube_app.dart';
import 'package:sapoche/tube/tube_player.dart';
import 'package:sapoche/tube/tube_widgets.dart';
import 'package:sapoche/tv/tv_models.dart';

import '../fake_backend.dart';
import '../tv/fake_tv_backend.dart';
import 'fake_tube_port.dart';

TvCard video(String id, {String? channelId}) => TvCard(
  kind: TvKind.video,
  id: id,
  title: 'Title $id',
  channel: 'Chan',
  channelId: channelId,
  views: '1K views',
  age: '1 day ago',
);

class Rig {
  Rig(this.tv, this.port);

  final FakeTvBackend tv;
  final FakeTubePort port;
}

Future<Rig> open(WidgetTester tester, {FakeTvBackend? tv}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final backend = FakeBackend();
  final settings = await AppSettings.load();
  final rig = Rig(
    tv ??
        (FakeTvBackend()
          ..homeValue = TvPage(
            shelves: [
              TvShelf(title: 'Recommended', cards: [video('v1'), video('v2')]),
            ],
          )),
    FakeTubePort(),
  );
  await tester.pumpWidget(
    TubeApp(
      tv: rig.tv,
      port: rig.port,
      backend: backend,
      settings: settings,
      update: UpdateController(backend),
    ),
  );
  await tester.pumpAndSettle();
  return rig;
}

Future<void> back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

/// Plays v1 from Home, with v2 and v3 beside it.
Future<void> playV1(WidgetTester tester, Rig rig) async {
  rig.tv.watchValue = TvWatchPage(
    videoId: 'v1',
    title: 'Title v1',
    channel: 'Chan',
    channelId: 'UC1',
    related: [
      TvShelf(title: '', cards: [video('v2'), video('v3')]),
    ],
  );
  await tester.tap(find.byKey(const ValueKey('tube-card-v1')));
  await tester.pump();
  // Playing: the spinner of the start goes
  rig.port.emit(
    const TubeState(
      videoId: 'v1',
      playing: true,
      duration: Duration(minutes: 10),
      position: Duration(minutes: 1),
      width: 1920,
      height: 1080,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> drag(
  WidgetTester tester,
  Finder finder,
  Offset from,
  Offset by,
) async {
  final box = tester.getRect(finder);
  final gesture = await tester.startGesture(box.topLeft + from);
  const steps = 8;
  for (var i = 0; i < steps; i++) {
    await gesture.moveBy(by / steps.toDouble());
    await tester.pump(const Duration(milliseconds: 16));
  }
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Home shows the feed; a video opens the watch page and plays', (
    tester,
  ) async {
    final rig = await open(tester);
    expect(find.text('Recommended'), findsOneWidget);
    await playV1(tester, rig);
    expect(rig.port.calls, contains('open v1'));
    expect(rig.tv.calls, contains('watch v1'));
    expect(find.byKey(const ValueKey('tube-details-v1')), findsOneWidget);
    // The related videos are listed under it
    expect(find.byKey(const ValueKey('tube-card-v3')), findsOneWidget);
  });

  testWidgets(
    'signed out with nothing on Home, it offers to sign in or to search',
    (tester) async {
      final tv = FakeTvBackend()
        ..homeValue = const TvPage(
          shelves: [],
          nudge: TvNudge(title: 'Try searching', text: 'Sign in for more'),
        );
      await open(tester, tv: tv);
      expect(find.text('Try searching'), findsOneWidget);
      expect(find.text('Sign in for more'), findsOneWidget);
      tv.homeValue = TvPage(
        shelves: [
          TvShelf(title: 'Recommended', cards: [video('v1')]),
        ],
      );
      await tester.tap(find.text(S.tvSignIn));
      await tester.pumpAndSettle();
      expect(find.text('Recommended'), findsOneWidget);
    },
  );

  testWidgets('signed out, Search is a button of the empty Home too', (
    tester,
  ) async {
    final tv = FakeTvBackend()
      ..homeValue = const TvPage(
        shelves: [],
        nudge: TvNudge(title: 'Try searching', text: 'Sign in for more'),
      );
    await open(tester, tv: tv);
    await tester.tap(find.widgetWithText(OutlinedButton, S.tvSearch));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tube-search-field')), findsOneWidget);
  });

  testWidgets(
    'in the small window only the picture shows, and the pages come back after',
    (tester) async {
      final rig = await open(tester);
      await playV1(tester, rig);
      await back(tester);
      // A page open in the tab is still there when the app comes back
      await tester.tap(find.byKey(const ValueKey('tube-search-home')));
      await tester.pumpAndSettle();
      rig.port.emit(
        const TubeState(
          videoId: 'v1',
          playing: true,
          width: 1920,
          height: 1080,
          pip: true,
        ),
      );
      await tester.pump();
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.byKey(const ValueKey('tube-pip')), findsOneWidget);
      expect(find.byType(Texture), findsOneWidget);
      rig.port.emit(
        const TubeState(
          videoId: 'v1',
          playing: true,
          width: 1920,
          height: 1080,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byKey(const ValueKey('tube-mini')), findsOneWidget);
      expect(find.byKey(const ValueKey('tube-search-field')), findsOneWidget);
    },
  );

  testWidgets(
    'Back shrinks the watch page to the mini player, and a tap on it opens it again',
    (tester) async {
      final rig = await open(tester);
      await playV1(tester, rig);
      await back(tester);
      expect(find.byKey(const ValueKey('tube-mini')), findsOneWidget);
      expect(find.text('Recommended'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tube-mini')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tube-mini')), findsNothing);
    },
  );

  testWidgets(
    'a swipe down on the picture shrinks the player, a swipe up on the mini player opens it',
    (tester) async {
      final rig = await open(tester);
      await playV1(tester, rig);
      await drag(
        tester,
        find.byKey(const ValueKey('tube-picture')),
        const Offset(200, 100),
        const Offset(0, 400),
      );
      expect(find.byKey(const ValueKey('tube-mini')), findsOneWidget);
      await drag(
        tester,
        find.byKey(const ValueKey('tube-mini')),
        const Offset(100, 30),
        const Offset(0, -500),
      );
      expect(find.byKey(const ValueKey('tube-mini')), findsNothing);
      expect(find.byKey(const ValueKey('tube-picture')), findsOneWidget);
    },
  );

  testWidgets('the mini player swiped sideways closes the video', (
    tester,
  ) async {
    final rig = await open(tester);
    await playV1(tester, rig);
    await back(tester);
    await drag(
      tester,
      find.byKey(const ValueKey('tube-mini')),
      const Offset(100, 30),
      const Offset(250, 0),
    );
    expect(rig.port.calls, contains('stop'));
    expect(find.byKey(const ValueKey('tube-mini')), findsNothing);
  });

  testWidgets(
    'a double tap on the right seeks 10 s, a sideways drag seeks where the finger ends',
    (tester) async {
      final rig = await open(tester);
      await playV1(tester, rig);
      final picture = find.byKey(const ValueKey('tube-picture'));
      final rect = tester.getRect(picture);
      final right = rect.topLeft + Offset(rect.width * 0.85, rect.height / 2);
      await tester.tapAt(right);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(right);
      await tester.pump(const Duration(milliseconds: 900));
      expect(rig.port.calls, contains('seekTo 70'));
      // Half the width: 45 s of the 90 s a whole width moves
      await drag(
        tester,
        picture,
        Offset(rect.width * 0.2, rect.height / 2),
        Offset(rect.width / 2, 0),
      );
      expect(rig.port.calls.last, 'seekTo 115');
    },
  );

  testWidgets(
    'full screen: the left third sets the brightness, the right third the volume, a swipe down leaves',
    (tester) async {
      final rig = await open(tester);
      await playV1(tester, rig);
      final picture = find.byKey(const ValueKey('tube-picture'));
      // A swipe up goes full screen
      await drag(
        tester,
        picture,
        const Offset(200, 150),
        const Offset(0, -150),
      );
      expect(find.byType(NavigationBar), findsNothing);
      final rect = tester.getRect(picture);
      await drag(
        tester,
        picture,
        Offset(rect.width * 0.1, rect.height / 2),
        const Offset(0, -100),
      );
      expect(rig.port.calls, contains('setBrightness'));
      expect(rig.port.brightnessValue, greaterThan(0.5));
      await drag(
        tester,
        picture,
        Offset(rect.width * 0.9, rect.height / 2),
        const Offset(0, 100),
      );
      expect(rig.port.calls, contains('setVolume'));
      expect(rig.port.volumeValue, lessThan(0.5));
      await drag(
        tester,
        picture,
        Offset(rect.width / 2, rect.height / 3),
        const Offset(0, 120),
      );
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(rig.port.calls, contains('resetBrightness'));
    },
  );

  testWidgets('Back in full screen leaves full screen first', (tester) async {
    final rig = await open(tester);
    await playV1(tester, rig);
    TubeControllerFinder.of(tester).setFullScreen(true);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
    await back(tester);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byKey(const ValueKey('tube-details-v1')), findsOneWidget);
    expect(rig.port.calls, isNot(contains('stop')));
  });

  testWidgets(
    'a video YouTube refuses the app opens in YouTube\'s embedded player, once',
    (tester) async {
      final rig = await open(tester);
      await playV1(tester, rig);
      rig.port.emit(const TubeState(videoId: 'v1', embed: true));
      rig.port.emit(const TubeState(videoId: 'v1', embed: true));
      await tester.pump();
      expect(rig.port.calls.where((c) => c == 'openEmbedded v1'), hasLength(1));
      expect(find.text(S.tubeEmbedded), findsOneWidget);
    },
  );

  testWidgets(
    'play on the mini player of a video in YouTube\'s player opens that player again',
    (tester) async {
      final rig = await open(tester);
      await playV1(tester, rig);
      rig.port.emit(const TubeState(videoId: 'v1', embed: true));
      await tester.pump();
      await back(tester);
      await tester.tap(find.byKey(const ValueKey('tube-mini-play')));
      await tester.pump();
      expect(rig.port.calls.where((c) => c == 'openEmbedded v1'), hasLength(2));
      expect(rig.port.calls, isNot(contains('play')));
    },
  );

  testWidgets('at the end the first related video plays', (tester) async {
    final rig = await open(tester);
    await playV1(tester, rig);
    rig.port.emit(const TubeState(videoId: 'v1', ended: true));
    await tester.pump();
    await tester.pump();
    expect(rig.port.calls, contains('open v2'));
  });

  testWidgets(
    'the channel under the video opens its page in the tab, the player shrunk',
    (tester) async {
      final rig = await open(tester);
      await playV1(tester, rig);
      await tester.tap(find.byKey(const ValueKey('tube-watch-channel')));
      await tester.pumpAndSettle();
      expect(rig.tv.calls, contains('channel UC1'));
      expect(find.byKey(const ValueKey('tube-mini')), findsOneWidget);
      // Back from the mini player goes back in the tab
      await back(tester);
      expect(find.text('Recommended'), findsOneWidget);
    },
  );

  testWidgets(
    'Subscriptions: signed out it asks to sign in; signed in, the channels then the feed',
    (tester) async {
      final tv = FakeTvBackend()
        ..homeValue = TvPage(
          shelves: [
            TvShelf(title: 'R', cards: [video('v1')]),
          ],
        );
      final rig = await open(tester, tv: tv);
      await tester.tap(find.byKey(const ValueKey('tube-tab-subscriptions')));
      await tester.pumpAndSettle();
      expect(find.text(S.tubeSignInHint), findsOneWidget);
      // Signing in shows the code; the fake approves at once and the page loads
      tv.subscriptionsValue = TvPage(
        shelves: [
          TvShelf(title: 'Today', cards: [video('s1')]),
        ],
        channels: const [
          TvCard(
            kind: TvKind.channel,
            id: 'subscribed:p1',
            title: 'Nastya',
            badges: ['NEW_CONTENT'],
          ),
        ],
      );
      await tester.tap(find.text(S.tvSignIn));
      await tester.pumpAndSettle();
      expect(rig.tv.calls, contains('signInStart'));
      expect(find.text('Nastya'), findsOneWidget);
      expect(find.byKey(const ValueKey('tube-new-videos')), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      await tester.tap(find.text('Nastya'));
      await tester.pumpAndSettle();
      expect(rig.tv.calls, contains('channel subscribed:p1'));
    },
  );

  testWidgets('Search shows the suggestions and then the results', (
    tester,
  ) async {
    final rig = await open(tester);
    rig.tv
      ..suggestValue = ['lofi girl']
      ..searchValue = TvPage(
        shelves: [
          TvShelf(title: '', cards: [video('r1')]),
        ],
      );
    await tester.tap(find.byKey(const ValueKey('tube-search-home')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('tube-search-field')),
      'lofi',
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('lofi girl'));
    await tester.pumpAndSettle();
    expect(rig.tv.calls, contains('search lofi girl'));
    expect(find.byKey(const ValueKey('tube-card-r1')), findsOneWidget);
  });

  testWidgets('You has the settings, with the interface the app opens in', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('tube-tab-you')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tube-interface')), findsOneWidget);
    expect(find.text(S.interfaceMode), findsOneWidget);
    expect(find.text(S.tubeVideoQuality), findsOneWidget);
  });
}

/// Reaches the controller of the app on screen.
abstract final class TubeControllerFinder {
  static TubeController of(WidgetTester tester) =>
      TubeScope.of(tester.element(find.byType(TubeShell))).player;
}
