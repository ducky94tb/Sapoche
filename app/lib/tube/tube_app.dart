import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_settings.dart';
import '../data/backend.dart';
import '../data/recent_searches.dart';
import '../data/update_controller.dart';
import '../strings.dart';
import '../theme/palette.dart';
import '../theme/theme.dart';
import '../tv/tv_backend.dart';
import '../tv/tv_models.dart';
import 'tube_pages.dart';
import 'tube_player.dart';
import 'tube_watch.dart';
import 'tube_widgets.dart';

/// The app in its YouTube mode on a phone: YouTube's pages and a player that shrinks to a mini player while browsing.
class TubeApp extends StatefulWidget {
  const TubeApp({
    super.key,
    required this.tv,
    required this.port,
    required this.backend,
    required this.settings,
    required this.update,
    this.recents,
  });

  final TvBackend tv;
  final TubePort port;
  final Backend backend;
  final AppSettings settings;
  final UpdateController update;
  final RecentSearches? recents;

  @override
  State<TubeApp> createState() => _TubeAppState();
}

class _TubeAppState extends State<TubeApp> {
  late final TubeController _player = TubeController(
    port: widget.port,
    tv: widget.tv,
  );

  @override
  void initState() {
    super.initState();
    _setLanguage();
    widget.settings.addListener(_setLanguage);
  }

  @override
  void dispose() {
    widget.settings.removeListener(_setLanguage);
    _player.dispose();
    super.dispose();
  }

  /// The person's choice, or else the language of the device when the app has it, or English.
  void _setLanguage() {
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
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.settings,
    builder: (context, _) => TubeScope(
      tv: widget.tv,
      player: _player,
      settings: widget.settings,
      backend: widget.backend,
      recents: widget.recents,
      child: MaterialApp(
        title: S.appName,
        debugShowCheckedModeBanner: false,
        theme: buildTheme(
          Palette.forAccent(widget.settings.accent, Brightness.dark),
        ),
        home: TubeShell(update: widget.update),
      ),
    ),
  );
}

enum TubeTab { home, subscriptions, you }

/// The tabs (Home, Subscriptions, You), each with its own pages, and the video's sheet over all of them. Back closes full
/// screen, then shrinks the watch page, then goes back in the tab, then to Home, then leaves the app.
class TubeShell extends StatefulWidget {
  const TubeShell({super.key, required this.update});

  final UpdateController update;

  @override
  State<TubeShell> createState() => _TubeShellState();
}

class _TubeShellState extends State<TubeShell> {
  var _tab = TubeTab.home;
  final _navigators = {
    for (final t in TubeTab.values) t: GlobalKey<NavigatorState>(),
  };

  TubeController get _player => TubeScope.of(context).player;

  void _back() {
    final player = _player;
    if (player.fullScreen) return player.setFullScreen(false);
    if (player.card != null && player.expanded) return player.minimize();
    final navigator = _navigators[_tab]!.currentState;
    if (navigator != null && navigator.canPop()) {
      navigator.pop();
      return;
    }
    if (_tab != TubeTab.home) return setState(() => _tab = TubeTab.home);
    unawaited(SystemNavigator.pop());
  }

  void _openInTab(TvCard card) {
    _player.minimize();
    final context = _navigators[_tab]!.currentContext;
    if (context != null) unawaited(tubeOpen(context, card));
  }

  void _select(TubeTab tab) {
    if (tab == _tab) {
      // The tab touched again goes back to its first page
      _navigators[tab]!.currentState?.popUntil((r) => r.isFirst);
      return;
    }
    setState(() => _tab = tab);
  }

  Widget _root(TubeTab tab) => switch (tab) {
    TubeTab.home => const TubeHome(),
    TubeTab.subscriptions => const TubeSubscriptions(),
    TubeTab.you => TubeYou(update: widget.update),
  };

  String _title(TubeTab tab) => switch (tab) {
    TubeTab.home => S.appName,
    TubeTab.subscriptions => S.tvSubscriptions,
    TubeTab.you => S.tubeYou,
  };

  Route<void>? _route(TubeTab tab, RouteSettings route) {
    Widget page;
    switch (route.name) {
      case '/':
        page = Builder(
          builder: (context) => Scaffold(
            appBar: AppBar(
              title: Text(
                _title(tab),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              actions: [
                IconButton(
                  key: ValueKey('tube-search-${tab.name}'),
                  tooltip: S.tvSearch,
                  icon: const Icon(Icons.search_rounded),
                  onPressed: () =>
                      Navigator.of(context).pushNamed(TubeRoutes.search),
                ),
              ],
            ),
            body: _root(tab),
          ),
        );
      case TubeRoutes.search:
        page = const TubeSearch();
      case TubeRoutes.channel:
        page = TubeChannelScreen(channelId: route.arguments as String? ?? '');
      case TubeRoutes.playlist:
        page = TubePlaylistScreen(
          args:
              route.arguments as TubePageArgs? ??
              const TubePageArgs(id: '', title: ''),
        );
      case TubeRoutes.page:
        page = TubePageScreen(
          args:
              route.arguments as TubePageArgs? ??
              const TubePageArgs(id: '', title: ''),
        );
      default:
        return null;
    }
    return MaterialPageRoute<void>(settings: route, builder: (_) => page);
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    const barHeight = 72.0;
    return ListenableBuilder(
      listenable: player,
      // In the small window the pages stay, unseen, so that each tab is where it was when the app comes back
      builder: (context, _) => Stack(
        children: [
          Offstage(
            offstage: player.state.pip,
            child: PopScope(
              canPop: false,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop) _back();
              },
              child: Stack(
                children: [
                  Scaffold(
                    body: IndexedStack(
                      index: _tab.index,
                      children: [
                        for (final tab in TubeTab.values)
                          HeroControllerScope.none(
                            child: Navigator(
                              key: _navigators[tab],
                              onGenerateRoute: (route) => _route(tab, route),
                            ),
                          ),
                      ],
                    ),
                    bottomNavigationBar: player.fullScreen
                        ? null
                        : NavigationBar(
                            height: barHeight,
                            selectedIndex: _tab.index,
                            onDestinationSelected: (i) =>
                                _select(TubeTab.values[i]),
                            destinations: [
                              NavigationDestination(
                                key: const ValueKey('tube-tab-home'),
                                icon: const Icon(Icons.home_outlined),
                                selectedIcon: const Icon(Icons.home_rounded),
                                label: S.tvHome,
                              ),
                              NavigationDestination(
                                key: const ValueKey('tube-tab-subscriptions'),
                                icon: const Icon(Icons.subscriptions_outlined),
                                selectedIcon: const Icon(
                                  Icons.subscriptions_rounded,
                                ),
                                label: S.tvSubscriptions,
                              ),
                              NavigationDestination(
                                key: const ValueKey('tube-tab-you'),
                                icon: const Icon(Icons.account_circle_outlined),
                                selectedIcon: const Icon(
                                  Icons.account_circle_rounded,
                                ),
                                label: S.tubeYou,
                              ),
                            ],
                          ),
                  ),
                  TubeWatchSheet(
                    bottomBar: barHeight + bottomInset,
                    openInTab: _openInTab,
                  ),
                ],
              ),
            ),
          ),
          if (player.state.pip)
            Positioned.fill(child: _PipPicture(player: player)),
        ],
      ),
    );
  }
}

/// The app in the small window over other apps: the picture alone, on black.
class _PipPicture extends StatelessWidget {
  const _PipPicture({required this.player});

  final TubeController player;

  @override
  Widget build(BuildContext context) {
    final texture = player.texture;
    final state = player.state;
    return ColoredBox(
      key: const ValueKey('tube-pip'),
      color: Colors.black,
      child: Center(
        child: texture == null
            ? null
            : AspectRatio(
                aspectRatio: state.aspectRatio,
                child: Texture(textureId: texture),
              ),
      ),
    );
  }
}
