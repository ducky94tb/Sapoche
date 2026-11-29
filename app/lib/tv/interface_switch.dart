import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;

import '../data/app_settings.dart';
import 'tv_backend.dart';

/// Whether this app can run its YouTube mode: the YouTube side is Android's.
bool get youtubeModeAvailable => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Stores the interface the person chose and, when it changes which one should show, reopens the app's screen on it at
/// once ([showing] is the interface on screen now). Choosing what already shows, or Automatic where it lands on the
/// same interface, changes nothing on screen.
Future<void> switchInterface({
  required AppSettings settings,
  required InterfaceMode mode,
  required AppInterface showing,
  required TvBackend tv,
}) async {
  if (mode == settings.interfaceMode) return;
  await settings.setInterfaceMode(mode);
  final next = appInterface(mode: mode, isTv: await tv.isTv(), youtubeAvailable: youtubeModeAvailable);
  if (next != showing) await tv.reopenInterface();
}
