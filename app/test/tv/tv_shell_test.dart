import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sapoche/data/app_settings.dart';
import 'package:sapoche/data/update_controller.dart';
import '../fake_backend.dart';
import 'package:sapoche/tv/tv_card_view.dart';
import 'package:sapoche/tv/tv_models.dart';
import 'package:sapoche/tv/tv_shell.dart';

import 'fake_tv_backend.dart';

TvCard card(String id, {TvKind kind = TvKind.video}) => TvCard(
  kind: kind,
  id: id,
  title: 'Title $id',
  channel: 'Chan',
  views: '1K views',
  age: '1 day ago',
);

TvShelf shelf(String title, List<String> ids, {String? more}) =>
    TvShelf(title: title, cards: [for (final id in ids) card(id)], more: more);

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

  testWidgets(
    'entering the page after its focus history is gone still focuses a card',
    (tester) async {
      await open(
        tester,
        shelves: [
          shelf('A', ['a1', 'a2']),
        ],
      );
      await press(tester, LogicalKeyboardKey.escape); // menu
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.select); // Settings
      await press(tester, LogicalKeyboardKey.escape); // its menu
      await press(tester, LogicalKeyboardKey.escape); // Home, menu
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
      await press(tester, LogicalKeyboardKey.select); // to Search
      final focus = FocusManager.instance.primaryFocus;
      expect(focus, isNotNull);
      expect(focus!.context, isNotNull);
      expect(focus.debugLabel, isNot('tv-page'));
    },
  );

  testWidgets('a Home of playlists only shows the message, not nothing', (
    tester,
  ) async {
    await open(
      tester,
      shelves: [
        TvShelf(
          title: 'Lists',
          cards: [card('p1', kind: TvKind.playlist)],
        ),
      ],
    );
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

  testWidgets('one press of Back acts once, by key or by the system', (
    tester,
  ) async {
    await open(
      tester,
      shelves: [
        shelf('A', ['a1']),
      ],
    );
    // Key: down, repeat, up from a card: the menu, not also the dialog
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    // The system's own Back for the same press is ignored
    await tester.binding.handlePopRoute();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(focusedCard(), isNull);
    expect(find.text('Leave Sapoche?'), findsNothing);
    // A system Back on its own acts once too: menu -> dialog
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Leave Sapoche?'), findsOneWidget);
  });

  testWidgets("back on Home's menu asks before leaving", (tester) async {
    await open(
      tester,
      shelves: [
        shelf('A', ['a1']),
      ],
    );
    await press(tester, LogicalKeyboardKey.escape);
    expect(focusedCard(), isNull); // in the page: back goes to the menu
    expect(find.text('Leave Sapoche?'), findsNothing);
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.text('Leave Sapoche?'), findsOneWidget);
    expect(find.text('Leave'), findsOneWidget);
    await tester.tap(find.text('Stay'));
    await tester.pumpAndSettle();
    expect(find.text('Leave Sapoche?'), findsNothing);
  });

  testWidgets('back on another section goes to Home first', (tester) async {
    await open(
      tester,
      shelves: [
        shelf('A', ['a1']),
      ],
    );
    await press(tester, LogicalKeyboardKey.escape); // menu
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select); // Settings
    expect(find.text('Interface'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.escape); // page -> menu
    await press(tester, LogicalKeyboardKey.escape); // menu, not Home -> Home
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
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('Automatic'), findsOneWidget);
    // Focus is on the first language; the remote reaches the choice of TV by the arrows, here put there directly
    Focus.of(tester.element(find.text('TV'))).requestFocus();
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.select);
    expect(settings.interfaceMode, InterfaceMode.tv);
  });

  testWidgets('playlist cards are not shown and an emptied row is dropped', (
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
        TvShelf(
          title: 'Only lists',
          cards: [card('p2', kind: TvKind.playlist)],
        ),
      ],
    );
    expect(find.byKey(const ValueKey('card-v1')), findsOneWidget);
    expect(find.byKey(const ValueKey('card-p1')), findsNothing);
    expect(find.text('Mixed'), findsOneWidget);
    expect(find.text('Only lists'), findsNothing);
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
}
