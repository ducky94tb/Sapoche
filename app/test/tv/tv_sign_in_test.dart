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
import 'package:sapoche/ui/widgets/qr_code_view.dart';

import '../fake_backend.dart';
import 'dialog_buttons.dart';
import 'fake_tv_backend.dart';

const nudge = TvNudge(title: 'Make it yours', text: 'Sign in or search');
final rows = TvPage(
  shelves: [
    TvShelf(
      title: 'Mine',
      cards: const [
        TvCard(kind: TvKind.video, id: 'v1', title: 'My video', channel: 'C', views: '1', age: '1d'),
      ],
    ),
  ],
);

Future<FakeTvBackend> open(
  WidgetTester tester, {
  FakeTvBackend? backend,
  String? language,
}) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(() => S.current = 'en');
  SharedPreferences.setMockInitialValues({});
  final tv = backend ?? FakeTvBackend();
  tv.homeValue = const TvPage(shelves: [], nudge: nudge);
  final fake = FakeBackend();
  final settings = await AppSettings.load();
  if (language != null) settings.language = language;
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

/// Home's Sign in button, OK on it.
Future<FakeTvBackend> openSignIn(
  WidgetTester tester, {
  Completer<TvSignInResult>? gate,
  String? language,
}) async {
  final tv = FakeTvBackend()..signInGate = gate ?? Completer();
  await open(tester, backend: tv, language: language);
  await press(tester, LogicalKeyboardKey.select);
  return tv;
}

void main() {
  setUp(() => S.current = 'en');

  testWidgets('the code and the address show in large type with a QR code of the address', (tester) async {
    await openSignIn(tester);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('On your phone or computer, go to'), findsOneWidget);
    expect(find.text('and enter'), findsOneWidget);
    final code = tester.widget<Text>(find.text('ABC-DEF-GHI'));
    expect(code.style!.fontSize!, greaterThanOrEqualTo(40));
    expect(code.style!.letterSpacing!, greaterThan(0));
    final url = tester.widget<Text>(find.text('https://www.google.com/device'));
    expect(url.style!.fontSize!, greaterThanOrEqualTo(24));
    expect(
      tester.widget<QrCodeView>(find.byType(QrCodeView)).data,
      'https://www.google.com/device',
    );
    expect(focusedDialogButton(), 'Cancel');
  });

  testWidgets('the texts are in Vietnamese too', (tester) async {
    await openSignIn(tester, language: 'vi');
    expect(find.text('Đăng nhập'), findsOneWidget);
    expect(find.text('Trên điện thoại hoặc máy tính, mở'), findsOneWidget);
    expect(find.text('và nhập mã'), findsOneWidget);
  });

  testWidgets('approval returns to Home, which reloads with the account\'s rows', (tester) async {
    final gate = Completer<TvSignInResult>();
    final tv = await openSignIn(tester, gate: gate);
    tv.homeValue = rows;
    gate.complete(TvSignInResult.approved);
    await tester.pumpAndSettle();
    expect(find.text('ABC-DEF-GHI'), findsNothing);
    expect(find.text('Mine'), findsOneWidget);
    expect(tv.calls.where((c) => c == 'home').length, 2);
    // Focus is on the new rows, not lost
    expect(
      FocusManager.instance.primaryFocus!.context!
          .findAncestorWidgetOfExactType<TvCardView>()
          ?.card
          .id,
      'v1',
    );
  });

  testWidgets('an expired code says so and New code asks again', (tester) async {
    final gate = Completer<TvSignInResult>();
    final tv = await openSignIn(tester, gate: gate);
    gate.complete(TvSignInResult.expired);
    await tester.pumpAndSettle();
    expect(find.text('The code has expired.'), findsOneWidget);
    expectFocusedLook(tester, 'New code', 'Back');
    tv.signInGate = Completer();
    tv.signInCodeValue = const TvSignInCode(userCode: 'XYZ-123');
    await press(tester, LogicalKeyboardKey.select);
    expect(tv.calls.where((c) => c == 'signInStart').length, 2);
    expect(find.text('XYZ-123'), findsOneWidget);
    expect(find.text('The code has expired.'), findsNothing);
    expect(focusedDialogButton(), 'Cancel');
  });

  testWidgets('a refusal says so and Back returns to Home signed out', (tester) async {
    final gate = Completer<TvSignInResult>();
    final tv = await openSignIn(tester, gate: gate);
    gate.complete(TvSignInResult.denied);
    await tester.pumpAndSettle();
    expect(find.text('Sign-in was refused.'), findsOneWidget);
    expect(focusedDialogButton(), 'Back');
    await back(tester);
    expect(find.text('Make it yours'), findsOneWidget);
    expect(find.text('Sign-in was refused.'), findsNothing);
    expect(tv.signedInValue, isFalse);
    expect(FocusManager.instance.primaryFocus, isNotNull);
  });

  testWidgets('Back while waiting cancels the wait, once', (tester) async {
    final tv = await openSignIn(tester);
    await back(tester);
    expect(tv.calls.where((c) => c == 'signInCancel').length, 1);
    expect(find.text('ABC-DEF-GHI'), findsNothing);
    expect(find.text('Make it yours'), findsOneWidget);
    expect(tv.signedInValue, isFalse);
  });

  testWidgets('the Back key itself does nothing; only the system back leaves', (tester) async {
    final tv = await openSignIn(tester);
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.text('ABC-DEF-GHI'), findsOneWidget);
    expect(tv.calls, isNot(contains('signInCancel')));
  });

  testWidgets('signed out, Home\'s nudge has Sign in and Search', (tester) async {
    await open(tester);
    expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Search'), findsOneWidget);
    final focused = FocusManager.instance.primaryFocus!.context!;
    expect(
      find.descendant(of: find.byWidget(focused.findAncestorWidgetOfExactType<FilledButton>()!), matching: find.text('Sign in')),
      findsOneWidget,
    );
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.byKey(const ValueKey('key-a')), findsOneWidget);
  });

  testWidgets('← from Search moves to Sign in, not to the menu', (tester) async {
    await open(tester);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    final focused = FocusManager.instance.primaryFocus!.context!;
    expect(
      find.descendant(of: find.byWidget(focused.findAncestorWidgetOfExactType<FilledButton>()!), matching: find.text('Sign in')),
      findsOneWidget,
    );
  });

  String? focusedText() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return null;
    String? found;
    void visit(Element e) {
      if (found == null && e.widget is Text) found = (e.widget as Text).data;
      if (found == null) e.visitChildren(visit);
    }
    (ctx as Element).visitChildren(visit);
    return found;
  }

  Future<FakeTvBackend> openSettingsSignedIn(WidgetTester tester) async {
    final tv = FakeTvBackend()..signedInValue = true;
    await open(tester, backend: tv);
    tv.homeValue = rows;
    // Menu: Home, Search, Subscriptions, Library, Settings
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);
    return tv;
  }

  testWidgets('Settings shows Sign out when signed in, and Sign out returns Home to the nudge', (tester) async {
    final tv = await openSettingsSignedIn(tester);
    expect(find.text('Signed in'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
    await tester.ensureVisible(find.text('Sign out'));
    final node = Focus.of(tester.element(find.text('Sign out')));
    node.requestFocus();
    await tester.pump();
    await press(tester, LogicalKeyboardKey.select);
    // Asks first, with the answer that keeps the account focused
    // It signs out of the YouTube account on this TV, not out of Sapoche
    expect(find.text('Sign out of YouTube on this TV?'), findsOneWidget);
    expect(S.tvSignOutTitle, 'Sign out of YouTube on this TV?');
    S.current = 'vi';
    expect(S.tvSignOutTitle, 'Đăng xuất YouTube trên TV này?');
    S.current = 'en';
    expectFocusedLook(tester, 'Cancel', 'Sign out');
    expect(tv.calls, isNot(contains('signOut')));
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedDialogButton(), 'Sign out');
    tv.homeValue = const TvPage(shelves: [], nudge: nudge);
    await press(tester, LogicalKeyboardKey.select);
    expect(tv.calls, contains('signOut'));
    expect(find.text('Signed in'), findsNothing);
    // Home is the nudge again
    await press(tester, LogicalKeyboardKey.arrowLeft);
    for (var i = 0; i < 4; i++) {
      await press(tester, LogicalKeyboardKey.arrowUp);
    }
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('Make it yours'), findsOneWidget);
  });

  testWidgets('Cancel in the Sign out question keeps the account', (tester) async {
    final tv = await openSettingsSignedIn(tester);
    await tester.ensureVisible(find.text('Sign out'));
    Focus.of(tester.element(find.text('Sign out'))).requestFocus();
    await tester.pump();
    await press(tester, LogicalKeyboardKey.select);
    await press(tester, LogicalKeyboardKey.select);
    expect(tv.calls, isNot(contains('signOut')));
    expect(find.text('Signed in'), findsOneWidget);
  });

  testWidgets('Settings signed out offers Sign in', (tester) async {
    await open(tester);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('Signed in'), findsNothing);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Sign out'), findsNothing);
  });

  /// Focus is on a real control, not on the page scope or nowhere.
  void expectRealFocus() {
    final focus = FocusManager.instance.primaryFocus;
    expect(focus, isNotNull);
    expect(focus!.context, isNotNull);
    expect(focus, isNot(isA<FocusScopeNode>()));
    expect(focus.debugLabel, isNot('tv-page'));
  }

  Future<void> focusSignOut(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Sign out'));
    Focus.of(tester.element(find.text('Sign out'))).requestFocus();
    await tester.pump();
  }

  testWidgets('after Sign out, focus is on a control (the same button, now Sign in)', (tester) async {
    final tv = await openSettingsSignedIn(tester);
    await focusSignOut(tester);
    await press(tester, LogicalKeyboardKey.select);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    expect(tv.signedInValue, isFalse);
    expectRealFocus();
    expect(focusedText(), 'Sign in');
  });

  testWidgets('after Sign in started from Settings, focus is on a control', (tester) async {
    final tv = FakeTvBackend();
    await open(tester, backend: tv);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);
    await tester.ensureVisible(find.text('Sign in'));
    Focus.of(tester.element(find.text('Sign in'))).requestFocus();
    await tester.pump();
    // The fake approves at once: the screen returns true
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('ABC-DEF-GHI'), findsNothing);
    expect(find.text('Signed in'), findsOneWidget);
    expectRealFocus();
    expect(focusedText(), 'Sign out');
  });

  testWidgets('a sign-out that fails says so, and the button keeps focus', (tester) async {
    final tv = await openSettingsSignedIn(tester);
    tv.signOutFailure = PlatformException(code: 'network');
    await focusSignOut(tester);
    await press(tester, LogicalKeyboardKey.select);
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('Couldn’t sign out. Try again.'), findsOneWidget);
    expect(find.text('Signed in'), findsOneWidget);
    expect(focusedText(), 'Sign out');
    // Home was not told: it still shows the rows
    expect(tv.calls.where((c) => c == 'home').length, 1);
  });

  testWidgets('when signInStart fails, the message shows with New code and Back, and New code retries', (tester) async {
    final tv = FakeTvBackend()..signInStartFailure = PlatformException(code: 'network');
    await open(tester, backend: tv);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('Couldn’t load videos. Check the connection.'), findsOneWidget);
    expectFocusedLook(tester, 'New code', 'Back');
    tv.signInStartFailure = null;
    tv.signInGate = Completer();
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('ABC-DEF-GHI'), findsOneWidget);
    expect(tv.calls.where((c) => c == 'signInStart').length, 2);
  });

  testWidgets('a double press on New code asks for one code', (tester) async {
    final gate = Completer<TvSignInResult>();
    final tv = await openSignIn(tester, gate: gate);
    gate.complete(TvSignInResult.expired);
    await tester.pumpAndSettle();
    tv.signInGate = Completer();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(tv.calls.where((c) => c == 'signInStart').length, 2);
  });
}
