import '../data/app_settings.dart';
import 'tv_backend.dart';

/// Stores the interface the person chose and, when it changes which one should show, reopens the app's screen on it at
/// once ([showingTv] is the interface on screen now). Choosing what already shows, or Automatic where it lands on the
/// same interface, changes nothing on screen.
Future<void> switchInterface({
  required AppSettings settings,
  required InterfaceMode mode,
  required bool showingTv,
  required TvBackend tv,
}) async {
  if (mode == settings.interfaceMode) return;
  await settings.setInterfaceMode(mode);
  if (useTvInterface(mode: mode, isTv: await tv.isTv()) != showingTv) await tv.reopenInterface();
}
