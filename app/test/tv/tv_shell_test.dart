import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sapoche/data/app_settings.dart';
import 'package:sapoche/data/update_controller.dart';
import '../fake_backend.dart';
import 'package:sapoche/tv/tv_app.dart';
import 'package:sapoche/tv/tv_card_view.dart';
import 'package:sapoche/tv/tv_channel.dart';
import 'package:sapoche/tv/tv_models.dart';
import 'package:sapoche/tv/tv_shell.dart';

import 'dialog_buttons.dart';
import 'fake_tv_backend.dart';

TvCard card(String id, {TvKind kind = TvKind.video}) => TvCard(
  kind: kind,
  id: id,
  title: 'Title $id',
  channel: 'Chan',
  views: '1K views',
  age: '1 day ago',
);

TvShelf shelf(
  String title,
  List<String> ids, {
  String? more,
  TvEndpoint from = TvEndpoint.browse,
}) => TvShelf(
  title: title,
  cards: [for (final id in ids) card(id)],
  more: more,
  moreFrom: from,
);

/// The id of the card that has focus, or null when focus is not on a card.
String? focusedCard() {
  final ctx = FocusManager.instance.primaryFocus?.context;
  return ctx?.findAncestorWidgetOfExactType<TvCardView>()?.card.id;
}

/// Where the focused card is drawn, scaled: the card's column is the thing inside the scale.
Rect scaledRect(WidgetTester tester) => tester.getRect(
  find
      .descendant(
        of: find.byKey(ValueKey('card-${focusedCard()}')),
        matching: find.byType(Column),
      )
      .first,
);

Future<FakeTvBackend> open(
  WidgetTester tester, {
  List<TvShelf> shelves = const [],
  AppSettings? settings,
}) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final tv = FakeTvBackend()..homeValue = TvPage(shelves: shelves);
  final s = settings ?? await AppSettings.load();
  await tester.pumpWidget(
    MaterialApp(
      home: TvShell(tv: tv, settings: s, backend: FakeBackend(), update: UpdateController(FakeBackend())),
    ),
  );
  await tester.pumpAndSettle();
  return tv;
}

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

/// Back as Android delivers it to the app: the system back (the shell ignores the Back key itself).
Future<void> systemBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

/// The platform calls made, SystemNavigator.pop among them.
List<MethodCall> recordSystem(WidgetTester tester) {
  final calls = <MethodCall>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      calls.add(call);
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return calls;
}

bool leftApp(List<MethodCall> calls) =>
    calls.any((c) => c.method == 'SystemNavigator.pop');

String? focusedButton() => focusedDialogButton();

/// The physical key sent with a simulated KEYCODE_BACK. The key simulator knows no Android scan code for Back (a real
/// remote's is synthesized), so any known one stands in; the TV code looks only at the logical key, goBack.
const backScanKey = PhysicalKeyboardKey.escape;

void main() {
  testWidgets(
    'focus moves to the first card when rows arrive after the first frame',
    (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final tv = FakeTvBackend()
        ..homeValue = TvPage(
          shelves: [
            shelf('A', ['a1', 'a2']),
          ],
        );
      final settings = await AppSettings.load();
      await tester.pumpWidget(
        MaterialApp(
          home: TvShell(tv: tv, settings: settings, backend: FakeBackend(), update: UpdateController(FakeBackend())),
        ),
      );
      expect(focusedCard(), isNull); // first frame: nothing has arrived yet
      await tester.pumpAndSettle();
      expect(focusedCard(), 'a1');
    },
  );

  testWidgets('right and down move along and between rows', (tester) async {
    await open(
      tester,
      shelves: [
        shelf('A', ['a1', 'a2', 'a3']),
        shelf('B', ['b1', 'b2']),
      ],
    );
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedCard(), 'a3');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedCard(), 'a3');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedCard(), 'b2'); // the nearest card to the same place
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusedCard(), 'a1');
  });

  testWidgets(
    'left from the first card opens the menu, right comes back to the same card',
    (tester) async {
      await open(
        tester,
        shelves: [
          shelf('A', ['a1', 'a2', 'a3']),
        ],
      );
      expect(find.text('Search'), findsNothing); // the menu shows icons only
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focusedCard(), 'a2');
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(focusedCard(), 'a1');
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(focusedCard(), isNull);
      expect(find.text('Search'), findsOneWidget); // widened
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focusedCard(), 'a1');
      expect(find.text('Search'), findsNothing);
    },
  );

  testWidgets(
    'coming back from the player keeps focus on the card that opened it',
    (tester) async {
      final tv = await open(
        tester,
        shelves: [
          shelf('A', ['a1', 'a2']),
        ],
      );
      final gate = tv.playGate = Completer<String>();
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.select);
      expect(tv.calls, contains('play a2'));
      // While the player is open, focus goes elsewhere (the menu)
      await press(tester, LogicalKeyboardKey.arrowLeft);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(focusedCard(), isNull);
      gate.complete('a2');
      await tester.pumpAndSettle();
      expect(focusedCard(), 'a2');
    },
  );

  testWidgets('a second OK while the player opens is ignored: one player', (
    tester,
  ) async {
    final tv = await open(
      tester,
      shelves: [
        shelf('A', ['a1', 'a2']),
      ],
    );
    final gate = tv.playGate = Completer<String>();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(tv.calls.where((c) => c.startsWith('play')), ['play a1']);
    gate.complete('a1');
    await tester.pumpAndSettle();
    expect(focusedCard(), 'a1');
    // Once the player closed, OK plays again
    tv.playGate = null;
    await press(tester, LogicalKeyboardKey.select);
    expect(tv.calls.where((c) => c.startsWith('play')), ['play a1', 'play a1']);
  });

  testWidgets('a second OK on a channel card opens one page, not two', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final backend = FakeBackend();
    final tv = FakeTvBackend()
      ..homeValue = TvPage(
        shelves: [
          TvShelf(title: 'A', cards: [card('UC1', kind: TvKind.channel)]),
        ],
      )
      ..channelValue = TvChannelPage(
        id: 'UC1',
        title: 'Some Channel',
        shelves: [
          TvShelf(title: 'Uploads', cards: [card('c1')]),
        ],
      );
    await tester.pumpWidget(
      TvApp(
        tv: tv,
        backend: backend,
        settings: await AppSettings.load(),
        update: UpdateController(backend),
      ),
    );
    await tester.pumpAndSettle();
    expect(focusedCard(), 'UC1');
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(tv.calls.where((c) => c.startsWith('channel')), ['channel UC1']);
    await systemBack(tester);
    expect(find.byType(TvChannelScreen), findsNothing);
    expect(focusedCard(), 'UC1');
  });

  testWidgets(
    'entering the page after its focus history is gone still focuses a card',
    (tester) async {
      await open(
        tester,
        shelves: [
          shelf('A', ['a1', 'a2']),
        ],
      );
      await systemBack(tester); // menu
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.select); // Settings
      await systemBack(tester); // its menu
      await systemBack(tester); // Home, menu
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focusedCard(), isNotNull);
    },
  );

  testWidgets(
    'an empty Home sends to Search, and something is always focused',
    (tester) async {
      await open(tester, shelves: const []);
      expect(
        find.text('Search'),
        findsOneWidget,
      ); // the button; the menu shows icons only
      expect(
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<FilledButton>(),
        isNotNull,
      );
      await press(tester, LogicalKeyboardKey.arrowRight); // Sign in has focus first
      await press(tester, LogicalKeyboardKey.select); // to Search
      final focus = FocusManager.instance.primaryFocus;
      expect(focus, isNotNull);
      expect(focus!.context, isNotNull);
      expect(focus.debugLabel, isNot('tv-page'));
    },
  );

  testWidgets('a Home of empty rows shows the message, not nothing', (
    tester,
  ) async {
    await open(tester, shelves: [const TvShelf(title: 'Lists', cards: [])]);
    expect(find.text('Lists'), findsNothing);
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<FilledButton>(),
      isNotNull,
    );
  });

  testWidgets(
    'the focused card and its outline stay inside the row after scrolling',
    (tester) async {
      await open(
        tester,
        shelves: [
          shelf('A', [for (var i = 0; i < 12; i++) 'a$i']),
        ],
      );
      final viewport = tester.getRect(find.byType(ListView).last);
      for (var i = 0; i < 8; i++) {
        await press(tester, LogicalKeyboardKey.arrowRight);
        final rect = scaledRect(tester);
        expect(
          rect.left,
          greaterThanOrEqualTo(viewport.left),
          reason: 'step $i',
        );
        expect(
          rect.right,
          lessThanOrEqualTo(viewport.right),
          reason: 'step $i',
        );
      }
      for (var i = 0; i < 8; i++) {
        await press(tester, LogicalKeyboardKey.arrowLeft);
        final rect = scaledRect(tester);
        expect(
          rect.left,
          greaterThanOrEqualTo(viewport.left),
          reason: 'back $i',
        );
        expect(
          rect.right,
          lessThanOrEqualTo(viewport.right),
          reason: 'back $i',
        );
      }
    },
  );

  testWidgets(
    'a failed more() is logged, its token stays usable, and the same row does not retry',
    (tester) async {
      final tv = await open(
        tester,
        shelves: [
          shelf('A', ['a1'], more: 'tokA'),
          shelf('B', ['b1']),
          shelf('C', ['c1']),
          shelf('D', ['d1']),
        ],
      );
      tv.failWith = PlatformException(code: 'network');
      // Rows B, C and D are within 2 of the last: the first down already asks
      await press(tester, LogicalKeyboardKey.arrowDown);
      List<String> asked() =>
          tv.calls.where((c) => c.startsWith('more')).toList();
      expect(asked(), ['more tokA']);
      await press(
        tester,
        LogicalKeyboardKey.arrowRight,
      ); // same row, no focus change
      expect(asked(), hasLength(1));
      await press(
        tester,
        LogicalKeyboardKey.arrowDown,
      ); // another row: may try again
      expect(asked(), ['more tokA', 'more tokA']);
    },
  );

  testWidgets(
    'a Back key alone is ignored: Android turns it into the system back',
    (tester) async {
      final calls = recordSystem(tester);
      await open(
        tester,
        shelves: [
          shelf('A', ['a1']),
        ],
      );
      // A remote's Back (Android KEYCODE_BACK) and a keyboard's Escape
      final keys = {
        LogicalKeyboardKey.goBack: backScanKey,
        LogicalKeyboardKey.escape: PhysicalKeyboardKey.escape,
      };
      for (final MapEntry(key: key, value: physical) in keys.entries) {
        // One press: down, repeat, up; none of them is handled
        expect(
          await tester.sendKeyDownEvent(key, physicalKey: physical),
          isFalse,
          reason: '$key down',
        );
        expect(
          await tester.sendKeyRepeatEvent(key, physicalKey: physical),
          isFalse,
          reason: '$key repeat',
        );
        expect(
          await tester.sendKeyUpEvent(key, physicalKey: physical),
          isFalse,
          reason: '$key up',
        );
        await tester.pumpAndSettle();
        expect(focusedCard(), 'a1');
        expect(find.text('Leave Sapoche?'), findsNothing);
      }
      expect(leftApp(calls), isFalse);
    },
  );

  testWidgets(
    "back on Home's menu asks before leaving; Back again only closes the question",
    (tester) async {
      final calls = recordSystem(tester);
      await open(
        tester,
        shelves: [
          shelf('A', ['a1']),
        ],
      );
      await systemBack(tester);
      expect(focusedCard(), isNull); // in the page: back goes to the menu
      expect(find.text('Leave Sapoche?'), findsNothing);
      await systemBack(tester);
      expect(find.text('Leave Sapoche?'), findsOneWidget);
      expect(find.text('Leave'), findsOneWidget);
      expect(focusedButton(), 'Stay');
      // The question is a route of its own: the system back closes it (= Stay), and only it
      await systemBack(tester);
      expect(find.text('Leave Sapoche?'), findsNothing);
      expect(find.byType(TvShell), findsOneWidget);
      expect(find.byKey(const ValueKey('card-a1')), findsOneWidget);
      expect(focusedButton(), isNull);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv-menu-home');
      expect(leftApp(calls), isFalse);
      // Asked again, Stay by OK closes it too
      await systemBack(tester);
      expect(find.text('Leave Sapoche?'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.select);
      expect(find.text('Leave Sapoche?'), findsNothing);
      expect(find.byType(TvShell), findsOneWidget);
      expect(leftApp(calls), isFalse);
    },
  );

  testWidgets(
    'the question keeps focus when Home has just been rebuilt (from another section)',
    (tester) async {
      // Signed out: Home is the message with its Search button, as on a TV without an account
      await open(tester, shelves: const []);
      await systemBack(tester); // menu
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.select); // Search
      await systemBack(tester); // its menu
      await systemBack(tester); // Home, menu
      await systemBack(tester); // the question
      expect(find.text('Leave Sapoche?'), findsOneWidget);
      expect(focusedButton(), 'Stay');
      // The remote stays in the question: Home's button does not take focus behind it
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focusedButton(), 'Leave');
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(focusedButton(), 'Stay');
      await press(tester, LogicalKeyboardKey.select);
      expect(find.text('Leave Sapoche?'), findsNothing);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv-menu-home');
    },
  );

  testWidgets('the question shows which answer has focus, and the remote stays in it', (
    tester,
  ) async {
    await open(
      tester,
      shelves: [
        shelf('A', ['a1']),
      ],
    );
    await systemBack(tester); // menu
    await systemBack(tester); // the question
    expectFocusedLook(tester, 'Stay', 'Leave');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expectFocusedLook(tester, 'Leave', 'Stay');
    // → past the last answer, ↑ and ↓: focus stays in the question
    for (final key in [
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
    ]) {
      await press(tester, key);
      expect(focusedButton(), isNotNull, reason: '$key');
      expect(find.text('Leave Sapoche?'), findsOneWidget);
    }
    expect(focusedCard(), isNull);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expectFocusedLook(tester, 'Stay', 'Leave');
  });

  testWidgets('Leave leaves the app', (tester) async {
    final calls = recordSystem(tester);
    await open(
      tester,
      shelves: [
        shelf('A', ['a1']),
      ],
    );
    await systemBack(tester); // menu
    await systemBack(tester); // the question
    expect(focusedButton(), 'Stay');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedButton(), 'Leave');
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('Leave Sapoche?'), findsNothing);
    expect(leftApp(calls), isTrue);
  });

  testWidgets(
    'one system Back on a channel page pops exactly that page, back to the card',
    (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final calls = recordSystem(tester);
      final backend = FakeBackend();
      final tv = FakeTvBackend()
        ..homeValue = TvPage(
          shelves: [
            TvShelf(
              title: 'A',
              cards: [
                card('v1'),
                card('UC1', kind: TvKind.channel),
              ],
            ),
          ],
        )
        ..channelValue = TvChannelPage(
          id: 'UC1',
          title: 'Some Channel',
          shelves: [
            TvShelf(title: 'Uploads', cards: [card('c1')]),
          ],
        );
      await tester.pumpWidget(
        TvApp(
          tv: tv,
          backend: backend,
          settings: await AppSettings.load(),
          update: UpdateController(backend),
        ),
      );
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focusedCard(), 'UC1');
      await press(tester, LogicalKeyboardKey.select);
      expect(find.byType(TvChannelScreen), findsOneWidget);
      expect(focusedCard(), 'c1');
      // The Back key itself is left to Android
      expect(
        await tester.sendKeyEvent(
          LogicalKeyboardKey.goBack,
          physicalKey: backScanKey,
        ),
        isFalse,
      );
      await tester.pumpAndSettle();
      expect(find.byType(TvChannelScreen), findsOneWidget);
      await systemBack(tester);
      expect(find.byType(TvChannelScreen), findsNothing);
      expect(find.byType(TvShell), findsOneWidget);
      // Exactly one step: the shell did not also take a Back (focus would be in the menu, or the question shown)
      expect(focusedCard(), 'UC1');
      expect(find.text('Leave Sapoche?'), findsNothing);
      expect(
        Navigator.of(tester.element(find.byType(TvShell))).canPop(),
        isFalse,
      );
      expect(leftApp(calls), isFalse);
    },
  );

  testWidgets('back on another section goes to Home first', (tester) async {
    await open(
      tester,
      shelves: [
        shelf('A', ['a1']),
      ],
    );
    await systemBack(tester); // menu
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select); // Settings
    expect(find.text('Interface'), findsOneWidget);
    await systemBack(tester); // page -> menu
    await systemBack(tester); // menu, not Home -> Home
    expect(find.text('Interface'), findsNothing);
    expect(find.text('Leave Sapoche?'), findsNothing);
    expect(find.byKey(const ValueKey('card-a1')), findsOneWidget);
  });

  testWidgets('settings lets a person choose the interface', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final settings = await AppSettings.load();
    await open(tester, settings: settings);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('Automatic'), findsOneWidget);
    // Focus is on the first language; the remote reaches the choice of TV by the arrows, here put there directly
    Focus.of(tester.element(find.text('TV'))).requestFocus();
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.select);
    expect(settings.interfaceMode, InterfaceMode.tv);
  });

  testWidgets('playlist cards open their page and an empty row is dropped', (
    tester,
  ) async {
    await open(
      tester,
      shelves: [
        TvShelf(
          title: 'Mixed',
          cards: [
            card('p1', kind: TvKind.playlist),
            card('v1'),
          ],
        ),
        const TvShelf(title: 'Nothing', cards: []),
      ],
    );
    expect(find.byKey(const ValueKey('card-v1')), findsOneWidget);
    expect(find.byKey(const ValueKey('card-p1')), findsOneWidget);
    expect(find.text('Mixed'), findsOneWidget);
    expect(find.text('Nothing'), findsNothing);
  });

  testWidgets('more rows load when focus nears the bottom, once per token', (
    tester,
  ) async {
    final tv = FakeTvBackend()
      ..homeValue = TvPage(
        shelves: [
          shelf('A', ['a1'], more: 'tokA'),
          shelf('B', ['b1'], more: 'tokB'),
          shelf('C', ['c1']),
          shelf('D', ['d1']),
          shelf('E', ['e1']),
          shelf('F', ['f1']),
        ],
      )
      ..moreValue = [
        shelf('', ['a2', 'a3']),
        shelf('Fresh', ['n1']),
      ];
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      MaterialApp(
        home: TvShell(tv: tv, settings: await AppSettings.load(), backend: FakeBackend(), update: UpdateController(FakeBackend())),
      ),
    );
    await tester.pumpAndSettle();
    expect(tv.calls.where((c) => c.startsWith('more')), isEmpty);
    for (var i = 0; i < 3; i++) {
      await press(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(focusedCard(), 'd1'); // fourth of six: within 2 rows of the last
    expect(tv.calls.where((c) => c.startsWith('more')), ['more tokA']);
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(tv.calls.where((c) => c == 'more tokA'), hasLength(1));
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.arrowUp);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedCard(), 'a3'); // the untitled shelf extended row A
    for (var i = 0; i < 6; i++) {
      await press(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(focusedCard(), 'n1'); // the titled shelf became the last row
    expect(find.text('Fresh'), findsOneWidget);
  });

  testWidgets(
    "a row's token goes back to the endpoint it came from, and an extended row takes the answer's",
    (tester) async {
      final tv = await open(
        tester,
        shelves: [
          shelf('A', ['a1'], more: 'tokA'),
          shelf('B', ['b1'], more: 'tokB', from: TvEndpoint.search),
          shelf('C', ['c1']),
          shelf('D', ['d1']),
        ],
      );
      tv.moreValue = [
        shelf('', ['a2'], more: 'tokA2', from: TvEndpoint.search),
      ];
      await press(tester, LogicalKeyboardKey.arrowDown); // within 2 rows of the last: asks
      expect(tv.moreAsked, [('tokA', TvEndpoint.browse)]);
      await press(tester, LogicalKeyboardKey.arrowDown); // another row: the next token not used yet
      expect(tv.moreAsked, [
        ('tokA', TvEndpoint.browse),
        ('tokA2', TvEndpoint.search),
      ]);
      tv.moreValue = const [];
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(tv.moreAsked.last, ('tokB', TvEndpoint.search));
    },
  );
}
