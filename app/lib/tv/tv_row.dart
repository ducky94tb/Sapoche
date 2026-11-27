import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';

import '../ui/widgets/motion.dart';
import 'tv_backend.dart';
import 'tv_card_view.dart';
import 'tv_models.dart';

/// One row of cards under its title. Which card has focus, and what the keys do, is up to [TvRows].
class TvRow extends StatelessWidget {
  const TvRow({
    super.key,
    required this.title,
    required this.cards,
    required this.nodes,
    required this.onKey,
    required this.onSelect,
    required this.onFocus,
  });

  /// The height of the cards' list: a card, and room around it for the outline and the bigger focused card.
  static const listHeight = TvCardView.height + 36;

  final String title;
  final List<TvCard> cards;

  /// One focus node per card, in order.
  final List<FocusNode> nodes;
  final KeyEventResult Function(int index, KeyEvent event) onKey;
  final void Function(int index) onSelect;
  final void Function(int index) onFocus;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(left: 32, top: 8),
        child: SizedBox(
          height: 32,
          child: title.isEmpty
              ? null
              : Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                  maxLines: 1,
                ),
        ),
      ),
      SizedBox(
        height: listHeight,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
          // Wide enough that the card next door is always built, so that the remote can move onto it
          scrollCacheExtent: const ScrollCacheExtent.pixels(1200),
          itemCount: cards.length,
          itemBuilder: (context, i) => _Slot(
            child: TvCardView(
              key: ValueKey('card-${cards[i].id}'),
              card: cards[i],
              focusNode: nodes[i],
              onSelect: () => onSelect(i),
              onKeyEvent: (_, event) => onKey(i, event),
              onFocusChange: (focused) {
                if (focused) onFocus(i);
              },
            ),
          ),
        ),
      ),
    ],
  );
}

/// A card and the room around it that its focused, bigger self needs (8% of 280 px is 11 px each side), so that
/// scrolling the slot into view scrolls the whole of the scaled card and its outline into view.
class _Slot extends StatelessWidget {
  const _Slot({required this.child});

  final Widget child;

  static const margin = 14.0;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: margin),
    child: child,
  );
}

/// The cards a row shows: playlists and pages are left out until their screens exist.
List<TvCard> tvPlayable(List<TvCard> cards) => [
  for (final c in cards)
    if (c.kind != TvKind.playlist && c.kind != TvKind.page) c,
];

/// Whether any of [shelves] has a card to show.
bool tvHasCards(List<TvShelf> shelves) =>
    shelves.any((s) => tvPlayable(s.cards).isNotEmpty);

class _RowData {
  _RowData(this.title, this.cards, this.more, this.moreFrom);

  final String title;
  final List<TvCard> cards;
  String? more;

  /// The endpoint [more] goes back to.
  TvEndpoint moreFrom;
  final nodes = <FocusNode>[];
  final key = GlobalKey();

  void syncNodes() {
    while (nodes.length < cards.length) {
      nodes.add(FocusNode(debugLabel: 'tv-card'));
    }
  }
}

/// A vertical list of [TvRow]s moved through with the remote: → and ← along a row, ↑ and ↓ between rows (to the card
/// nearest to the same place), OK to open a card. Near the last rows it asks [TvBackend.more] for more, once per token.
class TvRows extends StatefulWidget {
  const TvRows({
    super.key,
    required this.shelves,
    required this.tv,
    required this.onOpen,
    this.header,
    this.autofocus = true,
  });

  final List<TvShelf> shelves;
  final TvBackend tv;

  /// Opens a card. Focus comes back to the card when the returned future completes (the player closing).
  final FutureOr<void> Function(TvCard card) onOpen;

  /// Shown above the first row; ↑ from the first row is left to whatever is in it.
  final Widget? header;

  /// Whether the first card takes focus when the rows first appear.
  final bool autofocus;

  @override
  State<TvRows> createState() => _TvRowsState();
}

class _TvRowsState extends State<TvRows> {
  /// Within this many rows of the last, the next page of rows is asked for.
  static const _nearEnd = 2;

  var _rows = <_RowData>[];
  final _used = <String>{};
  var _generation = 0;
  var _loading = false;
  var _focusRow = 0;
  int? _failedRow;

  /// A card is being opened: the player or the channel page has not closed yet.
  var _opening = false;

  @override
  void initState() {
    super.initState();
    _rows = _build(widget.shelves);
    _takeFocus();
  }

  @override
  void didUpdateWidget(TvRows old) {
    super.didUpdateWidget(old);
    if (!identical(old.shelves, widget.shelves)) {
      final gone = _rows;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final row in gone) {
          for (final node in row.nodes) {
            node.dispose();
          }
        }
      });
      _generation++;
      _used.clear();
      _loading = false;
      _failedRow = null;
      _focusRow = 0;
      _rows = _build(widget.shelves);
      _takeFocus();
    }
  }

  @override
  void dispose() {
    for (final row in _rows) {
      for (final node in row.nodes) {
        node.dispose();
      }
    }
    super.dispose();
  }

  /// Playlists are phase 2's; a row left without a card goes.

  List<_RowData> _build(List<TvShelf> shelves) {
    final rows = [
      for (final s in shelves)
        _RowData(s.title, tvPlayable(s.cards), s.more, s.moreFrom),
    ];
    return rows.where((r) => r.cards.isNotEmpty).toList();
  }

  /// The first card takes focus and is scrolled into view: below a tall header (Search's keyboard) it can start off
  /// screen on a 960×540 dp TV.
  void _takeFocus() {
    if (!widget.autofocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _rows.isEmpty) return;
      _rows.first.syncNodes();
      final node = _rows.first.nodes.first;
      if (node.context == null) {
        node.requestFocus(); // not built yet: focus at least lands on it
      } else {
        _focusCard(0, 0, forward: true, rowChanged: true);
      }
    });
  }

  void _focusCard(
    int row,
    int index, {
    required bool forward,
    required bool rowChanged,
  }) {
    final node = _rows[row].nodes[index];
    final cardCtx = node.context;
    if (cardCtx == null) return;
    BuildContext ctx = cardCtx;
    cardCtx.visitAncestorElements((e) {
      if (e.widget is _Slot) {
        ctx = e;
        return false;
      }
      return true;
    });
    node.requestFocus();
    final policy = forward
        ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
        : ScrollPositionAlignmentPolicy.keepVisibleAtStart;
    final move = Motion.of(context, 150);
    if (rowChanged) {
      final rowCtx = _rows[row].key.currentContext;
      if (rowCtx != null) {
        Scrollable.ensureVisible(
          rowCtx,
          duration: move,
          alignmentPolicy: policy,
        );
      }
    }
    Scrollable.ensureVisible(ctx, duration: move, alignmentPolicy: policy);
  }

  /// The card of row [row] whose middle is the closest across to the middle of the focused one.
  int? _nearest(int row, FocusNode from) {
    final fromBox = from.context?.findRenderObject();
    if (fromBox is! RenderBox || !fromBox.attached) return null;
    final x = fromBox.localToGlobal(fromBox.size.center(Offset.zero)).dx;
    int? best;
    var bestDistance = double.infinity;
    final nodes = _rows[row].nodes;
    for (var i = 0; i < nodes.length; i++) {
      final box = nodes[i].context?.findRenderObject();
      if (box is! RenderBox || !box.attached) continue;
      final d = (box.localToGlobal(box.size.center(Offset.zero)).dx - x).abs();
      if (d < bestDistance) {
        best = i;
        bestDistance = d;
      }
    }
    return best;
  }

  KeyEventResult _onKey(int row, int index, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final cards = _rows[row].cards;
    if (key == LogicalKeyboardKey.arrowRight) {
      if (index + 1 < cards.length) {
        _focusCard(row, index + 1, forward: true, rowChanged: false);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (index == 0) return KeyEventResult.ignored; // the shell opens the menu
      _focusCard(row, index - 1, forward: false, rowChanged: false);
      return KeyEventResult.handled;
    }
    final down = key == LogicalKeyboardKey.arrowDown;
    if (down || key == LogicalKeyboardKey.arrowUp) {
      final target = down ? row + 1 : row - 1;
      if (target < 0) {
        return widget.header == null
            ? KeyEventResult.handled
            : KeyEventResult.ignored;
      }
      if (target >= _rows.length) return KeyEventResult.handled;
      final i = _nearest(target, _rows[row].nodes[index]);
      if (i != null) _focusCard(target, i, forward: down, rowChanged: true);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Opens the card unless one is opening or open already (a second OK pressed before the player or the channel page
  /// took the remote would open a second one).
  Future<void> _open(int row, int index) async {
    if (_opening) return;
    final card = _rows[row].cards[index];
    _opening = true;
    try {
      await widget.onOpen(card);
    } finally {
      _opening = false;
    }
    if (!mounted || row >= _rows.length) return;
    final at = _rows[row].cards.indexWhere((c) => c.id == card.id);
    if (at >= 0) _rows[row].nodes[at].requestFocus();
  }

  void _onFocus(int row) {
    _focusRow = row;
    _loadMore();
  }

  /// Near the last rows: the first token not used yet, from the top. An untitled shelf adds its cards to the row the
  /// token belonged to; titled ones become rows at the bottom.
  void _loadMore() {
    if (_loading || _focusRow < _rows.length - 1 - _nearEnd) return;
    // After a failure the same row does not ask again; moving to another row does
    if (_failedRow == _focusRow) return;
    final owner = _rows
        .where((r) => r.more != null && !_used.contains(r.more))
        .firstOrNull;
    if (owner == null) return;
    unawaited(_fetchMore(owner, owner.more!, owner.moreFrom));
  }

  Future<void> _fetchMore(_RowData owner, String token, TvEndpoint from) async {
    _used.add(token);
    _loading = true;
    final generation = _generation;
    final List<TvShelf> shelves;
    try {
      shelves = await widget.tv.more(token, from);
    } on PlatformException catch (e) {
      debugPrint('TV: more($token) failed: ${e.code} ${e.message}');
      if (generation == _generation) {
        _used.remove(token);
        _failedRow = _focusRow;
        _loading = false;
      }
      return;
    }
    if (generation == _generation) _loading = false;
    if (!mounted || generation != _generation) return;
    setState(() {
      _failedRow = null;
      for (final s in shelves) {
        final cards = tvPlayable(s.cards);
        if (s.title.isEmpty) {
          owner.cards.addAll(cards);
          owner.more = s.more;
          owner.moreFrom = s.moreFrom;
        } else if (cards.isNotEmpty) {
          _rows.add(_RowData(s.title, cards, s.more, s.moreFrom));
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    for (final row in _rows) {
      row.syncNodes();
    }
    return ListView(
      // Rows next to the focused one are built, so that ↑ and ↓ have a card to move onto
      scrollCacheExtent: ScrollCacheExtent.pixels(2 * (TvRow.listHeight + 40)),
      padding: const EdgeInsets.symmetric(vertical: 16),
      children: [
        ?widget.header,
        for (var r = 0; r < _rows.length; r++)
          TvRow(
            key: _rows[r].key,
            title: _rows[r].title,
            cards: _rows[r].cards,
            nodes: _rows[r].nodes,
            onKey: (i, e) => _onKey(r, i, e),
            onSelect: (i) => _open(r, i),
            onFocus: (_) => _onFocus(r),
          ),
      ],
    );
  }
}
