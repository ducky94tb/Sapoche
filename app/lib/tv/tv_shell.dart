import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_settings.dart';
import '../strings.dart';
import '../ui/widgets/motion.dart';
import 'tv_backend.dart';
import 'tv_card_view.dart';
import 'tv_focus.dart';
import 'tv_models.dart';
import 'tv_row.dart';

/// The places of the side menu (phase 2 adds Subscriptions and Library).
enum TvSection { home, search, settings }

/// The TV interface's frame: the side menu on the left and the chosen section beside it.
///
/// Focus is either in the menu or in the page. ← from the page's left edge opens the menu (which widens to show its
/// labels), → goes back to where the page had focus. Back goes page → menu → Home → "Leave Sapoche?".
class TvShell extends StatefulWidget {
  const TvShell({super.key, required this.tv, required this.settings});

  final TvBackend tv;
  final AppSettings settings;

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
    if (!mounted || _menu.hasFocus || _page.hasFocus) return;
    if (!_enterPage()) _focusMenu();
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

  /// True from a Back key going down until it comes up: Android turns an unhandled key-up into a second Back.
  var _backHeld = false;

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
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context, false),
            child: Text(S.tvStay),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(S.tvLeave),
          ),
        ],
      ),
    );
    if (leave == true) await SystemNavigator.pop();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (isBackKey(key)) {
      // One press acts once: its repeats and its release are consumed so that the system does not act on them
      if (event is KeyDownEvent) {
        _backHeld = true;
        _back();
      } else if (event is KeyUpEvent) {
        _backHeld = false;
      }
      return KeyEventResult.handled;
    }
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

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && !_backHeld) _back();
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
                  TvSection.home => _HomePage(
                    future: _home,
                    tv: widget.tv,
                    autofocus: !_menuOpen || _entering,
                    onRetry: () => setState(() => _home = widget.tv.home()),
                    onSearch: () => _select(TvSection.search),
                  ),
                  TvSection.search => Center(
                    child: Text(
                      S.tvSearch,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                  ),
                  TvSection.settings => _InterfaceChoice(
                    settings: widget.settings,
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

/// Home: YouTube's rows when there are any, else what YouTube says about it (signed out) with a way to Search.
class _HomePage extends StatelessWidget {
  const _HomePage({
    required this.future,
    required this.tv,
    required this.autofocus,
    required this.onRetry,
    required this.onSearch,
  });

  final Future<TvPage> future;
  final TvBackend tv;
  final bool autofocus;
  final VoidCallback onRetry;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) => FutureBuilder<TvPage>(
    future: future,
    builder: (context, snapshot) {
      final theme = Theme.of(context);
      if (snapshot.hasError) {
        return _Message(
          text: S.tvLoadFailed,
          action: S.tryAgain,
          onAction: onRetry,
          autofocus: autofocus,
        );
      }
      final page = snapshot.data;
      if (page == null) return const Center(child: CircularProgressIndicator());
      if (tvHasCards(page.shelves)) {
        return TvRows(
          shelves: page.shelves,
          tv: tv,
          autofocus: autofocus,
          onOpen: (card) => openCard(context, tv, card),
        );
      }
      final nudge = page.nudge;
      return _Message(
        title: nudge?.title,
        text: nudge?.text ?? '',
        action: S.tvSearch,
        onAction: onSearch,
        autofocus: autofocus,
        style: theme.textTheme,
      );
    },
  );
}

class _Message extends StatelessWidget {
  const _Message({
    this.title,
    required this.text,
    required this.action,
    required this.onAction,
    required this.autofocus,
    this.style,
  });

  final String? title;
  final String text;
  final String action;
  final VoidCallback onAction;
  final bool autofocus;
  final TextTheme? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (title != null && title!.isNotEmpty)
              Text(
                title!,
                style: theme.textTheme.headlineMedium,
                textAlign: TextAlign.center,
              ),
            if (text.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                text,
                style: theme.textTheme.bodyLarge,
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(
              autofocus: autofocus,
              onPressed: onAction,
              child: Text(action),
            ),
          ],
        ),
      ),
    );
  }
}

/// Settings until their page is built: the choice of interface, so that a person who picked TV on a phone can go back.
class _InterfaceChoice extends StatefulWidget {
  const _InterfaceChoice({required this.settings});

  final AppSettings settings;

  @override
  State<_InterfaceChoice> createState() => _InterfaceChoiceState();
}

class _InterfaceChoiceState extends State<_InterfaceChoice> {
  final _nodes = {
    for (final m in InterfaceMode.values)
      m: FocusNode(debugLabel: 'tv-interface-${m.name}'),
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _nodes[widget.settings.interfaceMode]!.requestFocus();
    });
  }

  @override
  void dispose() {
    for (final node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  static String _label(InterfaceMode m) => switch (m) {
    InterfaceMode.auto => S.interfaceAuto,
    InterfaceMode.tv => S.interfaceTv,
    InterfaceMode.phone => S.interfacePhone,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: widget.settings,
      builder: (context, _) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: FocusTraversalGroup(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(S.interfaceMode, style: theme.textTheme.headlineMedium),
                const SizedBox(height: 16),
                for (final mode in InterfaceMode.values)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: TvFocusable(
                      focusNode: _nodes[mode],
                      onSelect: () => widget.settings.interfaceMode = mode,
                      builder: (context, focused) => TvFocusFrame(
                        focused: focused,
                        radius: 12,
                        child: ColoredBox(
                          color: theme.colorScheme.surfaceContainerHigh,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 16,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  widget.settings.interfaceMode == mode
                                      ? Icons.radio_button_checked_rounded
                                      : Icons.radio_button_unchecked_rounded,
                                  color: theme.colorScheme.primary,
                                ),
                                const SizedBox(width: 16),
                                Text(
                                  _label(mode),
                                  style: theme.textTheme.titleMedium,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                Text(
                  S.interfaceHelp,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
