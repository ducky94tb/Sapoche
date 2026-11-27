import 'package:flutter/material.dart';

import '../data/app_settings.dart';
import '../data/backend.dart';
import '../data/recent_searches.dart';
import '../data/update_controller.dart';
import '../strings.dart';
import '../theme/palette.dart';
import '../theme/theme.dart';
import 'tv_backend.dart';
import 'tv_card_view.dart';
import 'tv_shell.dart';

export 'tv_card_view.dart' show TvRoutes;

/// The app as it runs on a TV: Sapoche's dark theme in the owner's accent colour.
class TvApp extends StatelessWidget {
  const TvApp({
    super.key,
    required this.tv,
    required this.backend,
    required this.settings,
    required this.update,
    this.recents,
  });

  final TvBackend tv;
  final Backend backend;
  final AppSettings settings;
  final UpdateController update;
  final RecentSearches? recents;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: settings,
    builder: (context, _) => MaterialApp(
      title: S.appName,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Palette.forAccent(settings.accent, Brightness.dark)),
      home: TvShell(tv: tv, settings: settings, recents: recents),
      onGenerateRoute: (route) => switch (route.name) {
        TvRoutes.channel => MaterialPageRoute<void>(
          settings: route,
          builder: (_) =>
              _ChannelPlaceholder(id: route.arguments as String? ?? ''),
        ),
        _ => null,
      },
    ),
  );
}

/// The channel page until its real one is built: the channel's id, and Back.
class _ChannelPlaceholder extends StatelessWidget {
  const _ChannelPlaceholder({required this.id});

  final String id;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Text(id, style: Theme.of(context).textTheme.headlineMedium),
    ),
  );
}
