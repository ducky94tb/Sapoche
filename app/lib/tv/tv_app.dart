import 'dart:ui' as ui;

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
import 'tv_channel.dart';
import 'tv_playlist.dart';
import 'tv_shell.dart';
import 'tv_sign_in.dart';

export 'tv_card_view.dart' show TvPageArgs, TvRoutes;

/// The app as it runs on a TV: Sapoche's dark theme in the owner's accent colour.
class TvApp extends StatefulWidget {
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
  State<TvApp> createState() => _TvAppState();
}

class _TvAppState extends State<TvApp> {
  @override
  void initState() {
    super.initState();
    _setLanguage(rebuild: false);
    widget.settings.addListener(_setLanguage);
  }

  @override
  void dispose() {
    widget.settings.removeListener(_setLanguage);
    super.dispose();
  }

  /// The person's choice, or else the language of the device when the app has it, or English (as the phone's app does).
  void _setLanguage({bool rebuild = true}) {
    final chosen = widget.settings.language;
    final device = ui.PlatformDispatcher.instance.locale.languageCode;
    final code = chosen != null && S.languages.contains(chosen)
        ? chosen
        : S.languages.contains(device)
        ? device
        : 'en';
    if (S.current == code) return;
    S.current = code;
    widget.backend.setLanguage(code);
    if (!rebuild) return;
    // Texts are read from [S] while the screens are built: every element is built again, once, after the frame
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      void again(Element element) {
        element.markNeedsBuild();
        element.visitChildren(again);
      }

      (context as Element).visitChildren(again);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.settings,
    builder: (context, _) => MaterialApp(
      title: S.appName,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(
        Palette.forAccent(widget.settings.accent, Brightness.dark),
      ),
      home: TvShell(
        tv: widget.tv,
        settings: widget.settings,
        backend: widget.backend,
        update: widget.update,
        recents: widget.recents,
      ),
      onGenerateRoute: (route) => switch (route.name) {
        TvRoutes.channel => MaterialPageRoute<void>(
          settings: route,
          builder: (_) => TvChannelScreen(
            tv: widget.tv,
            channelId: route.arguments as String? ?? '',
          ),
        ),
        TvRoutes.signIn => MaterialPageRoute<bool>(
          settings: route,
          builder: (_) => TvSignInScreen(tv: widget.tv),
        ),
        TvRoutes.playlist => MaterialPageRoute<void>(
          settings: route,
          builder: (_) => TvPlaylistScreen(
            tv: widget.tv,
            args: route.arguments as TvPageArgs? ??
                const TvPageArgs(id: '', title: ''),
          ),
        ),
        TvRoutes.page => MaterialPageRoute<void>(
          settings: route,
          builder: (_) => TvPageScreen(
            tv: widget.tv,
            args: route.arguments as TvPageArgs? ??
                const TvPageArgs(id: '', title: ''),
          ),
        ),
        _ => null,
      },
    ),
  );
}
