import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sapoche/data/app_settings.dart';
import 'package:sapoche/data/update_controller.dart';
import '../fake_backend.dart';
import 'package:sapoche/data/recent_searches.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/tv/tv_card_view.dart';
import 'package:sapoche/tv/tv_focus.dart';
import 'package:sapoche/tv/tv_keyboard.dart';
import 'package:sapoche/tv/tv_models.dart';
import 'package:sapoche/tv/tv_search.dart';
import 'package:sapoche/tv/tv_shell.dart';

import 'fake_tv_backend.dart';

TvCard card(String id) => TvCard(
  kind: TvKind.video,
  id: id,
  title: 'Title $id',
  channel: 'Chan',
  views: '1K views',
  age: '1 day ago',
);

TvShelf shelf(String title, List<String> ids) =>
    TvShelf(title: title, cards: [for (final id in ids) card(id)]);

String? focusedCard() => FocusManager.instance.primaryFocus?.context
    ?.findAncestorWidgetOfExactType<TvCardView>()
    ?.card
    .id;

bool focusIsOnKeyboard() =>
    FocusManager.instance.primaryFocus?.context
        ?.findAncestorWidgetOfExactType<TvKeyboard>() !=
    null;

const nudge = TvNudge(title: 'Make it yours', text: 'Sign in or search');

Future<FakeTvBackend> open(
  WidgetTester tester, {
  TvPage? home,
  FakeTvBackend? backend,
  double pixelRatio = 1,
}) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = pixelRatio;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final tv = backend ?? FakeTvBackend();
  if (home != null) tv.homeValue = home;
  await tester.pumpWidget(
    MaterialApp(
      home: TvShell(
        tv: tv,
        settings: await AppSettings.load(),
        backend: FakeBackend(),
        update: UpdateController(FakeBackend()),
        recents: await RecentSearches.load(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return tv;
}

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

/// Moves focus to the key or button of [name] and presses OK on it.
Future<void> pressKey(WidgetTester tester, String name) async {
  final focus = find
      .descendant(of: find.byKey(ValueKey(name)), matching: find.byType(GestureDetector))
      .first;
  Focus.of(tester.element(focus)).requestFocus();
  await tester.pump();
  await press(tester, LogicalKeyboardKey.select);
}

/// Home with only the nudge: Sign in has focus, → to its Search button and OK on it.
Future<void> openSearch(WidgetTester tester) async {
  await press(tester, LogicalKeyboardKey.arrowRight);
  await press(tester, LogicalKeyboardKey.select);
}

Future<FakeTvBackend> openSignedOut(
  WidgetTester tester, {
  FakeTvBackend? backend,
}) async {
  final tv = backend ?? FakeTvBackend();
  tv.homeValue = const TvPage(shelves: [], nudge: nudge);
  await open(tester, backend: tv);
  await openSearch(tester);
  return tv;
}

void main() {
  setUp(() => S.current = 'en');

  testWidgets('signed out, home shows the nudge and a search button', (
    tester,
  ) async {
    await open(tester, home: const TvPage(shelves: [], nudge: nudge));
    expect(find.text('Make it yours'), findsOneWidget);
    expect(find.text('Sign in or search'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Search'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
    expect(
      FocusManager.instance.primaryFocus!.context!
          .findAncestorWidgetOfExactType<FilledButton>(),
      isNotNull,
    );
    await openSearch(tester);
    expect(find.byKey(const ValueKey('key-a')), findsOneWidget);
  });

  testWidgets('the search button says Tìm kiếm in Vietnamese', (tester) async {
    S.current = 'vi';
    await open(tester, home: const TvPage(shelves: [], nudge: nudge));
    expect(find.widgetWithText(FilledButton, 'Tìm kiếm'), findsOneWidget);
  });

  testWidgets('home with shelves shows rows', (tester) async {
    await open(
      tester,
      home: TvPage(
        shelves: [
          shelf('One', ['a1', 'a2']),
          shelf('Two', ['b1', 'b2']),
        ],
      ),
    );
    expect(find.text('One'), findsOneWidget);
    expect(find.text('Two'), findsOneWidget);
    expect(find.byType(TvCardView), findsNWidgets(4));
    expect(focusedCard(), 'a1');
  });

  testWidgets(
    'typing on the keyboard asks for suggestions and OK on one searches it',
    (tester) async {
      final tv = FakeTvBackend()
        ..suggestValue = ['lofi beats', 'lofi hip hop']
        ..searchValue = TvPage(
          shelves: [
            shelf('', ['r1', 'r2']),
          ],
        );
      await openSignedOut(tester, backend: tv);
      expect(focusIsOnKeyboard(), isTrue);
      await pressKey(tester, 'key-l');
      await pressKey(tester, 'key-o');
      expect(find.text('lo|'), findsOneWidget);
      expect(tv.calls, containsAllInOrder(['suggest l', 'suggest lo']));
      expect(find.text('lofi beats'), findsOneWidget);
      await pressKey(tester, 'term-lofi beats');
      expect(tv.calls, contains('search lofi beats'));
      expect(find.text('lofi beats|'), findsOneWidget);
    },
  );

  testWidgets('a search shows its rows and the first card takes focus', (
    tester,
  ) async {
    final tv = FakeTvBackend()
      ..searchValue = TvPage(
        shelves: [
          shelf('Videos', ['r1', 'r2']),
        ],
      );
    await openSignedOut(tester, backend: tv);
    await pressKey(tester, 'key-a');
    await pressKey(tester, 'key-search');
    expect(tv.calls, contains('search a'));
    expect(find.text('Videos'), findsOneWidget);
    expect(find.byType(TvCardView), findsNWidgets(2));
    expect(focusedCard(), 'r1');
    // Up leads back to the keyboard
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusedCard(), isNull);
    expect(focusIsOnKeyboard(), isTrue);
  });

  testWidgets(
    'on a 1080p TV (960x540 dp) the first result card is scrolled into view below the Vietnamese keyboard',
    (tester) async {
      S.current = 'vi'; // the tallest keyboard: 7 rows
      final tv = FakeTvBackend()
        ..searchValue = TvPage(
          shelves: [
            shelf('', ['r1', 'r2']),
          ],
        );
      tv.homeValue = const TvPage(shelves: [], nudge: nudge);
      await open(tester, backend: tv, pixelRatio: 2); // Android TV lays a 1080p screen out at 320 dpi
      await openSearch(tester);
      await pressKey(tester, 'key-a');
      await pressKey(tester, 'key-search');
      expect(focusedCard(), 'r1');
      final viewport = Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;
      final rect = tester.getRect(find.byKey(const ValueKey('card-r1')));
      expect(viewport.top <= rect.top && rect.bottom <= viewport.bottom, isTrue, reason: '$rect is not inside $viewport');
      expect(viewport.left <= rect.left && rect.right <= viewport.right, isTrue, reason: '$rect is not inside $viewport');
    },
  );

  testWidgets('a search that fails shows the message and keeps the keyboard', (
    tester,
  ) async {
    final tv = await openSignedOut(tester);
    await pressKey(tester, 'key-a');
    tv.failWith = PlatformException(code: 'network');
    await pressKey(tester, 'key-search');
    expect(find.text(S.tvNoConnection), findsOneWidget);
    expect(find.textContaining('No connection'), findsOneWidget);
    expect(focusIsOnKeyboard(), isTrue);
    // And it still works: the same search again, now answered
    tv.failWith = null;
    tv.searchValue = TvPage(
      shelves: [
        shelf('', ['r1']),
      ],
    );
    await press(tester, LogicalKeyboardKey.select);
    expect(focusedCard(), 'r1');
    expect(find.text(S.tvNoConnection), findsNothing);
  });

  testWidgets('a search with nothing found says so and keeps the keyboard', (
    tester,
  ) async {
    await openSignedOut(tester);
    await pressKey(tester, 'key-a');
    await pressKey(tester, 'key-search');
    expect(find.text(S.tvNoResults), findsOneWidget);
    expect(focusIsOnKeyboard(), isTrue);
  });

  testWidgets('a suggestion whose search fails puts focus back on the keyboard', (
    tester,
  ) async {
    final tv = FakeTvBackend()..suggestValue = ['lofi beats'];
    await openSignedOut(tester, backend: tv);
    await pressKey(tester, 'key-l');
    tv.failWith = PlatformException(code: 'network');
    await pressKey(tester, 'term-lofi beats');
    expect(find.text(S.tvNoConnection), findsOneWidget);
    expect(find.byKey(const ValueKey('term-lofi beats')), findsNothing);
    expect(focusIsOnKeyboard(), isTrue);
  });

  testWidgets('a recent term that finds nothing puts focus back on the keyboard', (
    tester,
  ) async {
    // Search alone, entered without the keyboard ever having focus: the only thing focused is the recent term, so
    // when it goes there is no earlier focus for Flutter to fall back to and the scope itself is left with focus.
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'recent_searches': ['lofi'],
    });
    final tv = FakeTvBackend();
    final recents = await RecentSearches.load();
    final autofocus = ValueNotifier(false);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FocusScope(
            child: ValueListenableBuilder(
              valueListenable: autofocus,
              builder: (context, on, _) =>
                  TvSearch(tv: tv, recents: recents, autofocus: on),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final term = find.descendant(
      of: find.byKey(const ValueKey('term-lofi')),
      matching: find.byType(GestureDetector),
    );
    Focus.of(tester.element(term.first)).requestFocus();
    await tester.pump();
    autofocus.value = true; // the person is in the page now
    await tester.pump();
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text(S.tvNoResults), findsOneWidget);
    expect(find.byKey(const ValueKey('term-lofi')), findsNothing);
    expect(focusIsOnKeyboard(), isTrue);
  });

  testWidgets('the microphone fills the words and searches', (tester) async {
    final tv = FakeTvBackend()
      ..voiceValue = 'lofi'
      ..searchValue = TvPage(
        shelves: [
          shelf('', ['v1']),
        ],
      );
    await openSignedOut(tester, backend: tv);
    await pressKey(tester, 'tv-mic');
    expect(tv.calls, containsAllInOrder(['voiceSearch', 'search lofi']));
    expect(find.text('lofi|'), findsOneWidget);
    expect(focusedCard(), 'v1');
  });

  testWidgets('no microphone when the TV has no recognizer', (tester) async {
    final tv = FakeTvBackend()..voiceSupportedValue = false;
    await openSignedOut(tester, backend: tv);
    expect(tv.calls, contains('voiceSupported'));
    expect(find.byKey(const ValueKey('tv-mic')), findsNothing);
    expect(focusIsOnKeyboard(), isTrue);
  });

  testWidgets('a cancelled voice search keeps the microphone', (tester) async {
    final tv = FakeTvBackend(); // voiceValue null: nothing heard
    await openSignedOut(tester, backend: tv);
    await pressKey(tester, 'tv-mic');
    expect(tv.calls, contains('voiceSearch'));
    expect(tv.calls.where((c) => c.startsWith('search ')), isEmpty);
    expect(find.byKey(const ValueKey('tv-mic')), findsOneWidget);
    expect(find.text(S.tvSearchHint), findsOneWidget); // field as it was
    final focused = FocusManager.instance.primaryFocus!.context!;
    expect(
      focused.findAncestorWidgetOfExactType<TvFocusable>()?.key,
      const ValueKey('tv-mic'),
    );
  });

  testWidgets('recent searches show while the field is empty', (tester) async {
    await openSignedOut(tester);
    await pressKey(tester, 'key-b');
    await pressKey(tester, 'key-search');
    await pressKey(tester, 'key-clear');
    expect(find.text('Recent searches'), findsOneWidget);
    expect(find.byKey(const ValueKey('term-b')), findsOneWidget);
  });

  testWidgets('Back from Search goes to the menu', (tester) async {
    await openSignedOut(tester);
    expect(focusIsOnKeyboard(), isTrue);
    await tester.binding.handlePopRoute(); // Back, as Android delivers it
    await tester.pumpAndSettle();
    expect(focusIsOnKeyboard(), isFalse);
    expect(FocusManager.instance.primaryFocus, isNotNull);
  });

  testWidgets('left at the keyboard edge opens the menu, elsewhere moves', (
    tester,
  ) async {
    await openSignedOut(tester);
    await pressKey(tester, 'key-b');
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(find.byKey(const ValueKey('key-a')), findsOneWidget);
    expect(focusIsOnKeyboard(), isTrue); // moved to a
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focusIsOnKeyboard(), isFalse); // the menu
  });

  group('tone marks', () {
    test('go where Vietnamese puts them (modern style)', () {
      const sac = 0, huyen = 1, hoi = 2;
      final cases = {
        ('mưa', hoi): 'mửa', // a vowel with a diacritic takes it
        ('tôi', huyen): 'tồi',
        ('nay', huyen): 'này', // open, two vowels: the first
        ('hoi', hoi): 'hỏi',
        ('hoa', huyen): 'hoà', // oa, oe, uy: the second
        ('thuy', hoi): 'thuỷ',
        ('khoe', hoi): 'khoẻ',
        ('toan', sac): 'toán', // a consonant after: the last vowel
        ('qua', sac): 'quá', // the u of qu and the i of gi are the consonant's
        ('gia', huyen): 'già',
        ('gin', huyen): 'gìn',
        ('ngươi', huyen): 'người', // ươ: on ơ
        ('ngoai', huyen): 'ngoài', // three vowels: the middle one
        ('khuyu', hoi): 'khuỷu',
        ('tồi', sac): 'tối', // a toned word takes the new tone in place of the old
        ('viêt', 4): 'việt',
      };
      for (final MapEntry(key: (text, tone), value: want) in cases.entries) {
        expect(tvApplyTone(text, tone), want, reason: '$text + tone $tone');
      }
    });

    test('toggle, keep the case, and touch only the last word', () {
      expect(tvApplyTone('tồi', 1), 'tôi'); // the same tone again takes it off
      expect(tvApplyTone('toì', 1), 'toi');
      expect(tvApplyTone('toì', 0), 'tói'); // a tone in the wrong place moves to the right one
      expect(tvApplyTone('Ma', 3), 'Mã');
      expect(tvApplyTone('MA', 2), 'MẢ');
      expect(tvApplyTone('HOA', 1), 'HOÀ');
      expect(tvApplyTone('Gia', 1), 'Già');
      expect(tvApplyTone('bài hat', 0), 'bài hát');
      expect(tvApplyTone('nam ', 0), 'nam ');
      expect(tvApplyTone('xyz', 0), 'xýz');
      expect(tvApplyTone('', 0), '');
      expect(tvApplyTone('bcd', 0), 'bcd');
    });

    testWidgets('the Vietnamese rows show in Vietnamese only', (tester) async {
      await openSignedOut(tester);
      expect(find.byKey(const ValueKey('key-đ')), findsNothing);
      expect(find.byKey(const ValueKey('key-tone-0')), findsNothing);
    });

    testWidgets('a tone key marks the last vowel typed', (tester) async {
      S.current = 'vi';
      await open(tester, home: const TvPage(shelves: [], nudge: nudge));
      await openSearch(tester);
      await pressKey(tester, 'key-m');
      await pressKey(tester, 'key-a');
      await pressKey(tester, 'key-tone-1');
      expect(find.text('mà|'), findsOneWidget);
      await pressKey(tester, 'key-ơ');
      expect(find.text('màơ|'), findsOneWidget);
    });
  });
}
