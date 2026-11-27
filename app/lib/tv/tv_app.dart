import 'package:flutter/material.dart';

import '../data/app_settings.dart';
import '../data/backend.dart';
import '../data/update_controller.dart';
import '../strings.dart';
import '../theme/palette.dart';
import '../theme/theme.dart';
import 'tv_backend.dart';
import 'tv_shell.dart';

/// The app as it runs on a TV: Sapoche's dark theme in the owner's accent colour.
class TvApp extends StatelessWidget {
  const TvApp({
    super.key,
    required this.tv,
    required this.backend,
    required this.settings,
    required this.update,
  });

  final TvBackend tv;
  final Backend backend;
  final AppSettings settings;
  final UpdateController update;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: settings,
    builder: (context, _) => MaterialApp(
      title: S.appName,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Palette.forAccent(settings.accent, Brightness.dark)),
      home: const TvShell(),
    ),
  );
}
