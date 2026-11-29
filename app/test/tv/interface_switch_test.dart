import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sapoche/data/app_settings.dart';
import 'package:sapoche/tv/interface_switch.dart';

import 'fake_tv_backend.dart';

void main() {
  late AppSettings settings;
  late FakeTvBackend tv;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    settings = await AppSettings.load();
    tv = FakeTvBackend();
  });

  Future<void> pick(InterfaceMode mode, {required bool showingTv, bool showingYoutube = false}) => switchInterface(
    settings: settings,
    mode: mode,
    showing: showingYoutube ? AppInterface.youtube : (showingTv ? AppInterface.tv : AppInterface.phone),
    tv: tv,
  );

  test('on a phone, choosing TV reopens the app in the TV interface', () async {
    tv.tv = false;
    await pick(InterfaceMode.tv, showingTv: false);
    expect(tv.calls, contains('reopenInterface'));
  });

  test('on a phone, choosing Automatic keeps the phone interface and does not reopen', () async {
    tv.tv = false;
    settings.interfaceMode = InterfaceMode.phone;
    await pick(InterfaceMode.auto, showingTv: false);
    expect(tv.calls, isNot(contains('reopenInterface')));
    expect(settings.interfaceMode, InterfaceMode.auto);
  });

  test('on a TV, choosing Phone and tablet reopens the app in the phone interface', () async {
    tv.tv = true;
    await pick(InterfaceMode.phone, showingTv: true);
    expect(tv.calls, contains('reopenInterface'));
  });

  test('on a TV, choosing Automatic keeps the TV interface and does not reopen', () async {
    tv.tv = true;
    settings.interfaceMode = InterfaceMode.tv;
    await pick(InterfaceMode.auto, showingTv: true);
    expect(tv.calls, isNot(contains('reopenInterface')));
  });

  test('choosing what is already chosen does nothing', () async {
    tv.tv = false;
    await pick(InterfaceMode.auto, showingTv: false);
    expect(tv.calls, isEmpty);
  });

  test('the choice is stored before the app reopens', () async {
    tv.tv = false;
    String? storedAtReopen;
    tv.onReopen = () async {
      storedAtReopen = (await SharedPreferences.getInstance()).getString('interface_mode');
    };
    await pick(InterfaceMode.tv, showingTv: false);
    expect(storedAtReopen, 'tv');
  });

  test('on a phone, choosing YouTube reopens the app in the YouTube mode, and Automatic from there reopens too', () async {
    tv.tv = false;
    await pick(InterfaceMode.youtube, showingTv: false);
    expect(tv.calls, contains('reopenInterface'));
    tv.calls.clear();
    await pick(InterfaceMode.auto, showingTv: false, showingYoutube: true);
    expect(tv.calls, contains('reopenInterface'));
  });
}
