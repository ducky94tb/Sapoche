import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/recent_searches.dart';
import '../strings.dart';
import 'tv_backend.dart';
import 'tv_card_view.dart';
import 'tv_focus.dart';
import 'tv_keyboard.dart';
import 'tv_models.dart';
import 'tv_row.dart';

/// Search: the typed words and the microphone, the keyboard with the suggestions (or the last searches) beside it, and
/// the results below as rows. Focus is never lost: it stays on the keyboard when a search fails or finds nothing, and
/// goes to the first card when results arrive.
class TvSearch extends StatefulWidget {
  const TvSearch({
    super.key,
    required this.tv,
    this.recents,
    this.autofocus = true,
  });

  final TvBackend tv;
  final RecentSearches? recents;

  /// Whether the page may take focus (false while the person is in the side menu).
  final bool autofocus;

  @override
  State<TvSearch> createState() => _TvSearchState();
}

class _TvSearchState extends State<TvSearch> {
  var _text = '';
  var _suggestions = <String>[];
  var _shelves = <TvShelf>[];
  var _loading = false;
  String? _message;
  var _voice = false;
  var _generation = 0;
  final _entry = FocusNode(debugLabel: 'tv-keyboard-entry');

  @override
  void initState() {
    super.initState();
    unawaited(_checkVoice());
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.autofocus) _entry.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _entry.dispose();
    super.dispose();
  }

  Future<void> _checkVoice() async {
    bool supported;
    try {
      supported = await widget.tv.voiceSupported();
    } on PlatformException {
      supported = false;
    }
    if (mounted && supported) setState(() => _voice = true);
  }

  void _typed(String text) {
    if (text == _text) return;
    setState(() => _text = text);
    unawaited(_suggest(text));
  }

  Future<void> _suggest(String text) async {
    if (text.trim().isEmpty) {
      setState(() => _suggestions = []);
      return;
    }
    List<String> found;
    try {
      found = await widget.tv.suggest(text);
    } on PlatformException {
      found = const [];
    }
    if (mounted && text == _text) setState(() => _suggestions = found);
  }

  Future<void> _search(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    final generation = ++_generation;
    widget.recents?.add(q);
    setState(() {
      _text = q;
      _suggestions = [];
      _loading = true;
      _message = null;
      _shelves = [];
    });
    String? message;
    var shelves = <TvShelf>[];
    try {
      final page = await widget.tv.search(q);
      shelves = page.shelves;
      if (!tvHasCards(shelves)) message = S.tvNoResults;
    } on PlatformException catch (e) {
      message = e.code == 'network' ? S.tvNoConnection : S.tvLoadFailed;
    }
    if (!mounted || generation != _generation) return;
    setState(() {
      _loading = false;
      _message = message;
      _shelves = shelves;
    });
    // Nothing to land on in the results: if focus went with a suggestion that is gone, it goes to the keyboard
    if (!tvHasCards(shelves)) _keepFocus();
  }

  void _keepFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.autofocus) return;
      // Recover unless focus sits on something of this page that is still there: nowhere, the page's scope itself
      // (what is left when the focused thing was removed) and something outside the page all count as lost
      final scope = FocusScope.of(context);
      final focus = FocusManager.instance.primaryFocus;
      final onPage =
          focus != null &&
          focus != scope &&
          focus.context != null &&
          focus.canRequestFocus &&
          focus.ancestors.contains(scope);
      if (!onPage) _entry.requestFocus();
    });
  }

  Future<void> _speak() async {
    String? heard;
    try {
      heard = await widget.tv.voiceSearch();
    } on PlatformException {
      heard = null;
    }
    // Nothing heard or cancelled: the field stays as it was and focus stays on the microphone
    if (!mounted || heard == null || heard.trim().isEmpty) return;
    await _search(heard);
  }

  @override
  Widget build(BuildContext context) => TvRows(
    shelves: _shelves,
    tv: widget.tv,
    autofocus: widget.autofocus,
    onOpen: (card) => openCard(context, widget.tv, card),
    header: _header(context),
  );

  Widget _header(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 8, 32, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: TvKeyboard.width,
                child: _Field(text: _text),
              ),
              if (_voice) ...[
                const SizedBox(width: 16),
                TvFocusable(
                  key: const ValueKey('tv-mic'),
                  onSelect: _speak,
                  onKeyEvent: tvLeftInGrid,
                  builder: (context, focused) => TvFocusFrame(
                    focused: focused,
                    radius: 28,
                    child: Semantics(
                      label: S.tvVoice,
                      child: ColoredBox(
                        color: theme.colorScheme.primaryContainer,
                        child: const SizedBox(
                          width: 56,
                          height: 56,
                          child: Icon(Icons.mic_rounded),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TvKeyboard(
                text: _text,
                onChanged: _typed,
                onSearch: () => _search(_text),
                entryNode: _entry,
              ),
              const SizedBox(width: 32),
              Expanded(child: _sideList(theme)),
            ],
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: Text(_message!, style: theme.textTheme.bodyLarge),
              ),
            ),
        ],
      ),
    );
  }

  /// The suggestions for the typed words; with none typed, the last searches.
  Widget _sideList(ThemeData theme) {
    if (_text.trim().isNotEmpty) {
      return _TermList(
        title: S.tvSuggestions,
        terms: _suggestions,
        onSelect: _search,
      );
    }
    final recents = widget.recents;
    if (recents == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: recents,
      builder: (context, _) => _TermList(
        title: S.tvRecentSearches,
        terms: recents.terms,
        onSelect: _search,
      ),
    );
  }
}

/// The typed words in a box, with a caret at the end.
class _Field extends StatelessWidget {
  const _Field({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.search_rounded, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(
            child: text.isEmpty
                ? Text(
                    S.tvSearchHint,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  )
                : Text(
                    '$text|',
                    key: const ValueKey('tv-typed'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium,
                  ),
          ),
        ],
      ),
    );
  }
}

/// A column of words that can be searched with OK.
class _TermList extends StatelessWidget {
  const _TermList({
    required this.title,
    required this.terms,
    required this.onSelect,
  });

  final String title;
  final List<String> terms;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (terms.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(title, style: theme.textTheme.titleSmall),
        ),
        for (final term in terms.take(8))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: TvFocusable(
              key: ValueKey('term-$term'),
              onSelect: () => onSelect(term),
              onKeyEvent: tvLeftInGrid,
              builder: (context, focused) => TvFocusFrame(
                focused: focused,
                radius: 10,
                child: ColoredBox(
                  color: theme.colorScheme.surfaceContainerHigh,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Text(
                      term,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
