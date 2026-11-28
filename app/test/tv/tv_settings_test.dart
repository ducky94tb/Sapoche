import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sapoche/data/app_settings.dart';
import 'package:sapoche/data/backend.dart';
import 'package:sapoche/data/update_controller.dart';
import 'package:sapoche/data/update_info.dart';
import 'package:sapoche/strings.dart';
import 'package:sapoche/theme/accents.dart';
import 'package:sapoche/tv/tv_app.dart';
import 'package:sapoche/tv/tv_focus.dart';

import '../fake_backend.dart';
import 'dialog_buttons.dart';
import 'fake_tv_backend.dart';

class Rig {
  Rig(this.backend, this.settings, this.tv);
  final FakeTvBackend tv;
  final FakeBackend backend;
  final AppSettings settings;
}

Future<Rig> open(WidgetTester tester, {int ceiling = 0}) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(() => S.current = 'en');
  SharedPreferences.setMockInitialValues({});
  final backend = FakeBackend();
  final settings = await AppSettings.load();
  final tv = FakeTvBackend()..ceilingValue = ceiling;
  await tester.pumpWidget(
    TvApp(
      tv: tv,
      backend: backend,
      settings: settings,
      update: UpdateController(backend),
    ),
  );
  await tester.pumpAndSettle();
  // Menu: Home, Search, Subscriptions, Library, Settings
  await press(tester, LogicalKeyboardKey.arrowLeft);
  await press(tester, LogicalKeyboardKey.arrowDown);
  await press(tester, LogicalKeyboardKey.arrowDown);
  await press(tester, LogicalKeyboardKey.arrowDown);
  await press(tester, LogicalKeyboardKey.arrowDown);
  await press(tester, LogicalKeyboardKey.select);
  return Rig(backend, settings, tv);
}

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

/// Focus goes to the text and OK is pressed on it.
Future<void> choose(WidgetTester tester, String text) async {
  final finder = find.text(text).first;
  Focus.of(tester.element(finder)).requestFocus();
  await tester.pumpAndSettle();
  await press(tester, LogicalKeyboardKey.select);
}

String? focusedText() {
  final ctx = FocusManager.instance.primaryFocus?.context;
  if (ctx == null) return null;
  String? found;
  void visit(Element e) {
    if (found == null && e.widget is Text) found = (e.widget as Text).data;
    if (found == null) e.visitChildren(visit);
  }

  visit(ctx as Element);
  return found;
}

void main() {
  testWidgets('an available update shows its version and notes, and Install starts it', (tester) async {
    final rig = await open(tester);
    rig.backend.emit(
      const UpdateEvent(
        UpdateInfo(
          phase: UpdatePhase.available,
          installed: '1.0.0',
          version: '2.5.0',
          notes: '- Faster videos',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('2.5.0'), findsWidgets);
    expect(find.textContaining('Faster videos'), findsOneWidget);
    expect(find.textContaining('1.0.0'), findsWidgets);
    await choose(tester, 'Install');
    expect(rig.backend.calls, contains('updateDownload false'));

    // When it is downloaded, Install asks once, then installs
    rig.backend.emit(
      const UpdateEvent(
        UpdateInfo(phase: UpdatePhase.ready, installed: '1.0.0', version: '2.5.0'),
      ),
    );
    await tester.pumpAndSettle();
    await choose(tester, 'Install');
    expect(rig.backend.calls, isNot(contains('updateInstall')));
    await press(tester, LogicalKeyboardKey.select); // the confirmation has focus on Install
    expect(rig.backend.calls, contains('updateInstall'));
  });

  testWidgets('the question of Install shows which answer has focus, and the remote stays in it', (tester) async {
    final rig = await open(tester);
    rig.backend.emit(
      const UpdateEvent(
        UpdateInfo(phase: UpdatePhase.ready, installed: '1.0.0', version: '2.5.0'),
      ),
    );
    await tester.pumpAndSettle();
    await choose(tester, 'Install');
    expectFocusedLook(tester, 'Install', S.cancel);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expectFocusedLook(tester, S.cancel, 'Install');
    // → past the last answer, ↑ and ↓: focus stays in the question
    for (final key in [
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
    ]) {
      await press(tester, key);
      expect(focusedDialogButton(), isNotNull, reason: '$key');
    }
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expectFocusedLook(tester, 'Install', S.cancel);
    await press(tester, LogicalKeyboardKey.select);
    expect(rig.backend.calls, contains('updateInstall'));
  });

  testWidgets('changing the accent colour changes the focus outline colour', (tester) async {
    final rig = await open(tester);
    Color outline(String name) {
      final frame = find.ancestor(
        of: find.text(name),
        matching: find.byType(TvFocusFrame),
      );
      final box = tester.widget<AnimatedContainer>(
        find.descendant(of: frame, matching: find.byType(AnimatedContainer)).first,
      );
      return ((box.foregroundDecoration! as BoxDecoration).border! as Border).top.color;
    }

    await choose(tester, 'Blue'); // OK on it: it is the focused one
    expect(rig.settings.accent, isNotNull);
    final blue = outline('Blue');
    expect(blue, Theme.of(tester.element(find.text('Blue'))).colorScheme.primary);
    await choose(tester, 'Red');
    final red = outline('Red');
    expect(red, Theme.of(tester.element(find.text('Red'))).colorScheme.primary);
    expect(red, isNot(blue));
  });

  testWidgets('every row is reachable with up and down', (tester) async {
    await open(tester);
    final seen = <String>{};
    for (var i = 0; i < 40; i++) {
      final t = focusedText();
      if (t != null) seen.add(t);
      await press(tester, LogicalKeyboardKey.arrowDown);
    }
    // One thing of each row at least
    for (final row in [
      [S.languageSystem, 'English', 'Tiếng Việt'],
      [for (final (id, _) in accentPresets) S.accentName(id)],
      [S.interfaceAuto, S.interfaceTv, S.interfacePhone],
      [S.tvQualityAuto, '2160p 4K', '1440p', '1080p', '720p'],
      [S.updateCheck],
      ['Sapoche'],
    ]) {
      expect(seen.intersection(row.toSet()), isNotEmpty, reason: '$row');
    }
    // and back up to the first row
    for (var i = 0; i < 40; i++) {
      await press(tester, LogicalKeyboardKey.arrowUp);
    }
    expect([S.languageSystem, 'English', 'Tiếng Việt'], contains(focusedText()));
  });

  testWidgets('the quality row shows the stored ceiling', (tester) async {
    await open(tester, ceiling: 1080);
    Color? fill(String label) => tester
        .widget<ColoredBox>(
          find.ancestor(of: find.text(label), matching: find.byType(ColoredBox)).first,
        )
        .color;
    final primary = Theme.of(tester.element(find.text('1080p'))).colorScheme.primaryContainer;
    expect(fill('1080p'), primary);
    expect(fill('720p'), isNot(primary));
    expect(fill('Auto'), isNot(primary));
  });

  testWidgets('choosing Auto stores 0 and 1080p stores 1080', (tester) async {
    final rig = await open(tester);
    await choose(tester, '1080p');
    expect(rig.tv.calls, contains('setVideoCeiling 1080'));
    await choose(tester, 'Auto');
    expect(rig.tv.calls, contains('setVideoCeiling 0'));
    // The phone's own ceiling is never touched
    expect(rig.backend.calls.where((c) => c.startsWith('videoQuality')), isEmpty);
  });

  testWidgets('on a TV, choosing Phone and tablet reopens the app in that interface at once', (tester) async {
    final rig = await open(tester);
    await choose(tester, S.interfacePhone);
    expect(rig.settings.interfaceMode, InterfaceMode.phone);
    expect(rig.tv.calls, contains('reopenInterface'));
  });

  testWidgets('on a TV, choosing TV again does not reopen the app', (tester) async {
    final rig = await open(tester);
    await choose(tester, 'TV');
    expect(rig.tv.calls, isNot(contains('reopenInterface')));
  });

  testWidgets('language and interface are set, and the words change', (tester) async {
    final rig = await open(tester);
    await choose(tester, 'Tiếng Việt');
    expect(rig.settings.language, 'vi');
    expect(rig.backend.calls, contains('setLanguage vi'));
    expect(find.text('Giới thiệu'), findsOneWidget);
    await choose(tester, 'TV');
    expect(rig.settings.interfaceMode, InterfaceMode.tv);
    expect(focusedText(), isNotNull);
  });

  testWidgets('Back on the page goes to the menu and the page keeps something focused', (tester) async {
    await open(tester);
    await tester.binding.handlePopRoute(); // Back, as Android delivers it
    await tester.pumpAndSettle();
    expect(find.text('Language'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus, isNotNull);
    expect(find.text('Leave Sapoche?'), findsNothing);
  });
}
