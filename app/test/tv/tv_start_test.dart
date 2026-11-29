import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sapoche/data/app_settings.dart';

void main() {
  test('useTvInterface follows the mode and the device', () {
    for (final isTv in [true, false]) {
      expect(useTvInterface(mode: InterfaceMode.tv, isTv: isTv), isTrue);
      expect(useTvInterface(mode: InterfaceMode.phone, isTv: isTv), isFalse);
      expect(useTvInterface(mode: InterfaceMode.auto, isTv: isTv), isTv);
    }
  });

  test('the interface follows the mode; YouTube only where the app can have it', () {
    for (final isTv in [true, false]) {
      expect(appInterface(mode: InterfaceMode.youtube, isTv: isTv, youtubeAvailable: true), AppInterface.youtube);
      expect(appInterface(mode: InterfaceMode.youtube, isTv: isTv, youtubeAvailable: false), AppInterface.phone);
      expect(appInterface(mode: InterfaceMode.tv, isTv: isTv, youtubeAvailable: true), AppInterface.tv);
      expect(appInterface(mode: InterfaceMode.phone, isTv: isTv, youtubeAvailable: true), AppInterface.phone);
      expect(appInterface(mode: InterfaceMode.auto, isTv: isTv, youtubeAvailable: true), isTv ? AppInterface.tv : AppInterface.phone);
      expect(useTvInterface(mode: InterfaceMode.youtube, isTv: isTv), isFalse);
    }
  });

  test('the interface mode is remembered', () async {
    SharedPreferences.setMockInitialValues({});
    final first = await AppSettings.load();
    expect(first.interfaceMode, InterfaceMode.auto);
    first.interfaceMode = InterfaceMode.tv;
    final again = await AppSettings.load();
    expect(again.interfaceMode, InterfaceMode.tv);
  });
}
