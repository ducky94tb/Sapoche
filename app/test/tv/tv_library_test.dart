import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sapoche/data/app_settings.dart';
import 'package:sapoche/data/update_controller.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/tv/tv_app.dart';
import 'package:sapoche/tv/tv_card_view.dart';
import 'package:sapoche/tv/tv_models.dart';

import '../fake_backend.dart';
import 'fake_tv_backend.dart';

TvCard card(String id, {TvKind kind = TvKind.video}) => TvCard(
  kind: kind,
  id: id,
  title: 'Title $id',
  channel: 'Chan',
  views: '1K views',
  age: '1 day ago',
);

TvPage pageOf(String title, List<TvCard> cards) =>
    TvPage(shelves: [TvShelf(title: title, cards: cards)]);

Future<FakeTvBackend> open(WidgetTester tester, FakeTvBackend tv) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final fake = FakeBackend();
  final settings = await AppSettings.load();
  await tester.pumpWidget(
    TvApp(
      tv: tv,
      backend: fake,
      settings: settings,
      update: UpdateController(fake),
    ),
  );
  await tester.pumpAndSettle();
  return tv;
}

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<void> back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

/// Moves from Home through the menu to [label] and opens it.
Future<void> goTo(WidgetTester tester, String label) async {
  await press(tester, LogicalKeyboardKey.arrowLeft);
  final item = find.text(label);
  expect(item, findsOneWidget);
  Focus.of(tester.element(item)).requestFocus();
  await tester.pumpAndSettle();
  await press(tester, LogicalKeyboardKey.select);
}

String? focusedCardId() => FocusManager.instance.primaryFocus?.context
    ?.findAncestorWidgetOfExactType<TvCardView>()
    ?.card
    .id;

bool buttonFocused() =>
    FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<FilledButton>() !=
    null;

FakeTvBackend signedIn() => FakeTvBackend()
  ..signedInValue = true
  ..homeValue = pageOf('Home', [card('h1')]);

void main() {
  testWidgets(
    'signed out, Subscriptions and Library show the sign-in message with Sign in',
    (tester) async {
      final tv = await open(
        tester,
        FakeTvBackend()
          ..homeValue = pageOf('H', [card('h1')])
          ..signInGate = Completer(),
      );
      await goTo(tester, S.tvSubscriptions);
      expect(find.text(S.tvSignInForSubscriptions), findsOneWidget);
      expect(find.widgetWithText(FilledButton, S.tvSignIn), findsOneWidget);
      expect(buttonFocused(), isTrue);
      expect(tv.calls, isNot(contains('subscriptions')));

      await goTo(tester, S.tvLibrary);
      expect(find.text(S.tvSignInForLibrary), findsOneWidget);
      expect(buttonFocused(), isTrue);
      expect(tv.calls, isNot(contains('library')));

      // Sign in opens the sign-in screen; Back returns to the message with focus on it
      await press(tester, LogicalKeyboardKey.select);
      expect(tv.calls, contains('signInStart'));
      await back(tester);
      expect(find.text(S.tvSignInForLibrary), findsOneWidget);
      expect(FocusManager.instance.primaryFocus?.context, isNotNull);
    },
  );

  testWidgets('signing in from Library loads the rows and focuses a card', (
    tester,
  ) async {
    final tv = FakeTvBackend()
      ..homeValue = pageOf('H', [card('h1')])
      ..libraryValue = pageOf('Shortcuts', [card('FEhistory', kind: TvKind.page)]);
    await open(tester, tv);
    await goTo(tester, S.tvLibrary);
    // The fake approves at once, so the sign-in screen closes with true and the Library asks again
    await press(tester, LogicalKeyboardKey.select); // Sign in
    expect(tv.signedInValue, isTrue);
    expect(tv.calls, contains('library'));
    expect(find.byKey(const ValueKey('card-FEhistory')), findsOneWidget);
    expect(focusedCardId(), 'FEhistory');
  });

  testWidgets('Subscriptions shows the feed as rows', (tester) async {
    final tv = signedIn()
      ..subscriptionsValue = TvPage(
        shelves: [
          TvShelf(title: 'Today', cards: [card('s1'), card('s2')]),
          TvShelf(title: 'Earlier', cards: [card('s3')]),
        ],
      );
    await open(tester, tv);
    await goTo(tester, S.tvSubscriptions);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Earlier'), findsOneWidget);
    expect(find.byKey(const ValueKey('card-s2')), findsOneWidget);
    expect(focusedCardId(), 's1');
    // OK on a video plays it
    await press(tester, LogicalKeyboardKey.select);
    expect(tv.calls, contains('play s1'));
  });

  testWidgets(
    'Subscriptions puts the subscribed channels in a row above the feed, and OK opens one',
    (tester) async {
      final tv = signedIn()
        ..subscriptionsValue = TvPage(
          shelves: [
            TvShelf(title: 'Today', cards: [card('s1')]),
          ],
          channels: [
            TvCard(kind: TvKind.channel, id: 'subscribed:p1', title: 'Nastya', badges: ['NEW_CONTENT']),
            TvCard(kind: TvKind.channel, id: 'subscribed:p2', title: 'Lofi Girl'),
          ],
        );
      await open(tester, tv);
      await goTo(tester, S.tvSubscriptions);
      expect(find.text(S.tvSubscribedChannels), findsOneWidget);
      expect(find.text('Nastya'), findsOneWidget);
      // Only the channel with videos not seen yet has the dot
      expect(find.byKey(const ValueKey('tv-new-videos')), findsOneWidget);
      expect(focusedCardId(), 'subscribed:p1');
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focusedCardId(), 'subscribed:p2');
      await press(tester, LogicalKeyboardKey.select);
      expect(tv.calls, contains('channel subscribed:p2'));
      await back(tester);
      // Down from the channels is the feed
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focusedCardId(), 's1');
    },
  );

  testWidgets('Subscriptions without channels starts on the feed', (tester) async {
    final tv = signedIn()..subscriptionsValue = pageOf('Today', [card('s1')]);
    await open(tester, tv);
    await goTo(tester, S.tvSubscriptions);
    expect(find.text(S.tvSubscribedChannels), findsNothing);
    expect(focusedCardId(), 's1');
  });

  testWidgets(
    'Library shows History, Watch later, Liked and Playlists rows',
    (tester) async {
      final tv = signedIn()
        ..libraryValue = pageOf('Shortcuts', [
          card('FEhistory', kind: TvKind.page),
          card('FEplaylist_aggregation', kind: TvKind.page),
        ])
        ..watchLaterValue = pageOf('', [card('w1')])
        ..likedValue = pageOf('', [card('l1')])
        ..historyValue = pageOf('', [card('y1')]);
      await open(tester, tv);
      await goTo(tester, S.tvLibrary);
      expect(find.text(S.tvLibrary), findsWidgets);
      expect(find.text(S.tvWatchLater), findsOneWidget);
      expect(find.text(S.tvLiked), findsOneWidget);
      expect(find.text(S.tvHistory), findsOneWidget);
      expect(find.byKey(const ValueKey('card-FEplaylist_aggregation')), findsOneWidget);
      expect(focusedCardId(), 'FEhistory');

      // A page tile opens the generic page and is never played
      tv.pageValues['FEplaylist_aggregation'] = pageOf('Your playlists', [
        card('PL1', kind: TvKind.playlist),
      ]);
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.select);
      expect(tv.calls, contains('page FEplaylist_aggregation'));
      expect(tv.calls.where((c) => c.startsWith('play ')), isEmpty);
      expect(find.text('Title FEplaylist_aggregation'), findsWidgets);
      expect(find.text('Your playlists'), findsOneWidget);
      expect(focusedCardId(), 'PL1');

      // OK on a playlist card opens the playlist, still no play
      tv.playlistValue = TvPlaylistPage(id: 'PL1', title: 'Mix', cards: [card('pv1'), card('pv2')]);
      await press(tester, LogicalKeyboardKey.select);
      expect(tv.calls, contains('playlist PL1'));
      expect(tv.calls.where((c) => c.startsWith('play ')), isEmpty);

      // Back, Back return to the Library; Back once more goes to the menu, not out of the app
      await back(tester);
      expect(find.text('Your playlists'), findsOneWidget);
      await back(tester);
      expect(find.text(S.tvWatchLater), findsOneWidget);
      expect(focusedCardId(), isNotNull);
    },
  );

  testWidgets('a row with no cards is left out of the Library', (tester) async {
    final tv = signedIn()
      ..libraryValue = pageOf('S', [card('FEhistory', kind: TvKind.page)])
      ..historyValue = pageOf('', [card('y1')]);
    await open(tester, tv);
    await goTo(tester, S.tvLibrary);
    expect(find.text(S.tvWatchLater), findsNothing);
    expect(find.text(S.tvLiked), findsNothing);
    expect(find.text(S.tvHistory), findsOneWidget);
  });

  testWidgets(
    'a playlist card opens the playlist page and its first video plays from OK',
    (tester) async {
      final tv = signedIn()
        ..subscriptionsValue = pageOf('Lists', [card('PL1', kind: TvKind.playlist)])
        ..playlistValue = TvPlaylistPage(
          id: 'PL1',
          title: 'Road trip',
          cards: [card('pv1'), card('pv2')],
        );
      await open(tester, tv);
      await goTo(tester, S.tvSubscriptions);
      expect(focusedCardId(), 'PL1');
      await press(tester, LogicalKeyboardKey.select);
      expect(tv.calls, contains('playlist PL1'));
      expect(tv.calls, isNot(contains('play PL1')));
      expect(find.text('Title PL1'), findsWidgets);
      expect(focusedCardId(), 'pv1');
      await press(tester, LogicalKeyboardKey.select);
      expect(tv.calls, contains('play pv1'));
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focusedCardId(), 'pv2');
      await back(tester);
      expect(focusedCardId(), 'PL1');
    },
  );

  testWidgets('an empty playlist shows a message with Back, focused', (
    tester,
  ) async {
    final tv = signedIn()
      ..subscriptionsValue = pageOf('Lists', [card('PL1', kind: TvKind.playlist)])
      ..playlistValue = const TvPlaylistPage(id: 'PL1', title: 'Empty');
    await open(tester, tv);
    await goTo(tester, S.tvSubscriptions);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text(S.tvNoResults), findsOneWidget);
    expect(buttonFocused(), isTrue);
    await press(tester, LogicalKeyboardKey.select); // Back
    expect(focusedCardId(), 'PL1');
  });

  testWidgets('a failed Subscriptions load offers Try again', (tester) async {
    final tv = signedIn();
    await open(tester, tv);
    tv.failWith = PlatformException(code: 'network');
    // account() fails too, so the load fails before the feed is asked
    await goTo(tester, S.tvSubscriptions);
    expect(find.text(S.tvNoConnection), findsOneWidget);
    expect(buttonFocused(), isTrue);
    tv.failWith = null;
    tv.subscriptionsValue = pageOf('Now', [card('s1')]);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('Now'), findsOneWidget);
    expect(focusedCardId(), 's1');
  });

  testWidgets(
    'a sign-out found while Subscriptions loads shows Sign in at once',
    (tester) async {
      // Signed in when asked, but YouTube refuses the refresh: the feed is empty and the TV is now signed out
      final tv = signedIn()..signsOutOnAccountPage = true;
      await open(tester, tv);
      await goTo(tester, S.tvSubscriptions);
      expect(tv.calls, contains('subscriptions'));
      expect(find.text(S.tvSignInForSubscriptions), findsOneWidget);
      expect(find.text(S.tvNoResults), findsNothing);
      expect(buttonFocused(), isTrue);
    },
  );

  testWidgets('a sign-out found while Library loads shows Sign in at once', (
    tester,
  ) async {
    final tv = signedIn()..signsOutOnAccountPage = true;
    await open(tester, tv);
    await goTo(tester, S.tvLibrary);
    expect(tv.calls, contains('library'));
    expect(find.text(S.tvSignInForLibrary), findsOneWidget);
    expect(find.text(S.tvNoResults), findsNothing);
    expect(buttonFocused(), isTrue);
  });

  testWidgets('signed in with nothing to show, Subscriptions says so', (
    tester,
  ) async {
    final tv = signedIn();
    await open(tester, tv);
    await goTo(tester, S.tvSubscriptions);
    expect(find.text(S.tvNoResults), findsOneWidget);
    expect(find.text(S.tvSignInForSubscriptions), findsNothing);
  });
}
