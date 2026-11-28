import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_settings.dart';
import '../data/backend.dart';
import '../data/recent_searches.dart';
import '../data/update_controller.dart';
import '../strings.dart';
import '../ui/widgets/motion.dart';
import 'tv_backend.dart';
import 'tv_card_view.dart' show TvRoutes;
import 'tv_focus.dart';
import 'tv_home.dart';
import 'tv_models.dart';
import 'tv_search.dart';
import 'tv_settings.dart';

/// The places of the side menu (phase 2 adds Subscriptions and Library).
enum TvSection { home, search, settings }

/// The TV interface's frame: the side menu on the left and the chosen section beside it.
///
/// Focus is either in the menu or in the page. ← from the page's left edge opens the menu (which widens to show its
/// labels), → goes back to where the page had focus. Back goes page → menu → Home → "Leave Sapoche?".
///
/// Back has one source: the system back (the route's pop, through [PopScope]). The Back key itself is left to Android,
/// which turns one press into one system back; acting on the key too made one press act twice.
class TvShell extends StatefulWidget {
  const TvShell({
    super.key,
    required this.tv,
    required this.settings,
    required this.backend,
    required this.update,
    this.recents,
  });

  final TvBackend tv;
  final AppSettings settings;

  /// The phone's backend: Settings keeps the language and the picture quality the way the phone does.
  final Backend backend;
  final UpdateController update;

  /// The last searches; Search shows none when it is null.
  final RecentSearches? recents;

  @override
  State<TvShell> createState() => _TvShellState();
}

class _TvShellState extends State<TvShell> {
  var _section = TvSection.home;
  var _menuOpen = false;

  /// True while a section chosen in the menu is being built: it takes focus even though the menu still has it.
  var _entering = false;
  late Future<TvPage> _home = widget.tv.home();

  final _menu = FocusScopeNode(debugLabel: 'tv-menu');
  final _page = FocusScopeNode(debugLabel: 'tv-page');
  final _items = {
    for (final s in TvSection.values)
      s: FocusNode(debugLabel: 'tv-menu-${s.name}'),
  };

  @override
  void dispose() {
    _menu.dispose();
    _page.dispose();
    for (final node in _items.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _focusMenu() => _items[_section]!.requestFocus();

  /// Focus goes to where the page had it; when that is gone (its nodes were disposed with the old page), to the first
  /// thing the page can focus. Answers false when the page has nothing to focus.
  bool _enterPage() {
    final last = _page.focusedChild;
    if (last != null && last.canRequestFocus && last.context != null) {
      last.requestFocus();
      return true;
    }
    final first = _page.traversalDescendants.firstOrNull;
    first?.requestFocus();
    return first != null;
  }

  /// Some element always has focus: when a page change left it nowhere (the focused button went with its page), it goes
  /// to the page, or to the menu when the page has nothing to focus.
  void _keepFocus() {
    if (!mounted || _menu.hasFocus) return;
    // The page scope itself holding focus is nowhere: its focused thing went (a scope has focus when nothing inside does)
    if (_page.hasFocus && FocusManager.instance.primaryFocus != _page) return;
    if (!_enterPage()) _focusMenu();
  }

  /// Home asks again (after a sign-in or a sign-out), and focus is kept once its rows or its message are there.
  void _reloadHome() {
    setState(() {
      _home = widget.tv.home();
    });
    _home.then((_) {}, onError: (_) {}).whenComplete(() {
      WidgetsBinding.instance.addPostFrameCallback((_) => _keepFocus());
    });
  }

  Future<void> _signIn() async {
    final signedIn = await Navigator.of(context).pushNamed<bool>(TvRoutes.signIn);
    if (signedIn == true && mounted) _reloadHome();
  }

  void _select(TvSection section) {
    if (section == _section) {
      _enterPage();
      return;
    }
    setState(() {
      _section = section;
      _entering = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _entering = false;
      _keepFocus();
    });
  }

  /// One step up for one system back. The question is a route of its own: a system back while it shows closes it, as
  /// Stay does, and does not come here.
  Future<void> _back() async {
    if (!_menu.hasFocus) return _focusMenu();
    if (_section != TvSection.home) {
      setState(() => _section = TvSection.home);
      return _focusMenu();
    }
    final leave = await showDialog<bool>(
      context: context,
      animationStyle: Motion.dialog(context),
      builder: (context) => AlertDialog(
        title: Text(S.tvLeaveTitle),
        actions: [
          TvDialogButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            label: S.tvStay,
          ),
          TvDialogButton(
            onPressed: () => Navigator.pop(context, true),
            label: S.tvLeave,
          ),
        ],
      ),
    );
    if (leave == true) await SystemNavigator.pop();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    // Not ours: Android turns the unhandled key into the system back, which [PopScope] receives
    if (isBackKey(key)) return KeyEventResult.ignored;
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.arrowLeft && !_menu.hasFocus) {
      _focusMenu();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight && _menu.hasFocus) {
      _enterPage();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Whether the page may take focus by itself: not while the menu has it (unless a section is being entered), and not
  /// while a route lies over the shell ("Leave Sapoche?", a channel page), which would lose it behind that route.
  bool get _pageAutofocus =>
      (!_menuOpen || _entering) && (ModalRoute.of(context)?.isCurrent ?? true);

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _back();
    },
    child: Focus(
      autofocus: true,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        body: Row(
          children: [
            FocusScope(
              node: _menu,
              onFocusChange: (focused) => setState(() => _menuOpen = focused),
              child: _Menu(
                section: _section,
                open: _menuOpen,
                nodes: _items,
                onSelect: _select,
              ),
            ),
            Expanded(
              child: FocusScope(
                node: _page,
                child: switch (_section) {
                  TvSection.home => TvHome(
                    future: _home,
                    tv: widget.tv,
                    autofocus: _pageAutofocus,
                    onRetry: () => setState(() => _home = widget.tv.home()),
                    onSearch: () => _select(TvSection.search),
                    onSignIn: _signIn,
                  ),
                  TvSection.search => TvSearch(
                    tv: widget.tv,
                    recents: widget.recents,
                    autofocus: _pageAutofocus,
                  ),
                  TvSection.settings => TvSettings(
                    settings: widget.settings,
                    backend: widget.backend,
                    update: widget.update,
                    tv: widget.tv,
                    onAccountChanged: _reloadHome,
                  ),
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Menu extends StatelessWidget {
  const _Menu({
    required this.section,
    required this.open,
    required this.nodes,
    required this.onSelect,
  });

  final TvSection section;
  final bool open;
  final Map<TvSection, FocusNode> nodes;
  final void Function(TvSection) onSelect;

  static String _label(TvSection s) => switch (s) {
    TvSection.home => S.tvHome,
    TvSection.search => S.tvSearch,
    TvSection.settings => S.tvSettings,
  };

  static IconData _icon(TvSection s) => switch (s) {
    TvSection.home => Icons.home_rounded,
    TvSection.search => Icons.search_rounded,
    TvSection.settings => Icons.settings_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: Motion.of(context, 150),
      width: open ? 260 : 88,
      color: scheme.surfaceContainer,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: FocusTraversalGroup(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final s in TvSection.values)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: TvFocusable(
                  focusNode: nodes[s],
                  onSelect: () => onSelect(s),
                  builder: (context, focused) => AnimatedContainer(
                    duration: Motion.of(context, 120),
                    height: 56,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: BoxDecoration(
                      color: focused
                          ? scheme.primaryContainer
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(
                        color: focused ? scheme.primary : Colors.transparent,
                        width: 3,
                      ),
                    ),
                    // The menu grows over 150 ms; the row keeps its width and is cut off meanwhile
                    child: ClipRect(
                      child: OverflowBox(
                        alignment: Alignment.centerLeft,
                        minWidth: 0,
                        maxWidth: 180,
                        child: Row(
                          children: [
                            Icon(
                              _icon(s),
                              color: s == section
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant,
                            ),
                            if (open) ...[
                              const SizedBox(width: 16),
                              Expanded(
                                child: Text(
                                  _label(s),
                                  maxLines: 1,
                                  overflow: TextOverflow.clip,
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(
                                        fontWeight: s == section
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                      ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
