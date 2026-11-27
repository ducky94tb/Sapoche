import 'package:flutter/material.dart';

import '../strings.dart';
import 'tv_focus.dart';

/// The Vietnamese vowels with their five tone marks, in the order sắc, huyền, hỏi, ngã, nặng.
const _toned = {
  'a': 'áàảãạ',
  'ă': 'ắằẳẵặ',
  'â': 'ấầẩẫậ',
  'e': 'éèẻẽẹ',
  'ê': 'ếềểễệ',
  'i': 'íìỉĩị',
  'o': 'óòỏõọ',
  'ô': 'ốồổỗộ',
  'ơ': 'ớờởỡợ',
  'u': 'úùủũụ',
  'ư': 'ứừửữự',
  'y': 'ýỳỷỹỵ',
};

/// The five tone marks as they are drawn on the keys, in the order of [_toned].
const tvToneMarks = ['´', '`', '?', '~', '.'];

/// Every toned letter (lower case) and the plain vowel and tone (0 to 4) it is made of.
final _plain = {
  for (final e in _toned.entries)
    for (var t = 0; t < 5; t++) e.value[t]: (e.key, t),
};

/// Puts tone [tone] (0 sắc, 1 huyền, 2 hỏi, 3 ngã, 4 nặng) on the last vowel of the last word of [text]. A vowel that
/// has the tone already loses it (the key works both ways); one with another tone takes the new one. Text without a
/// vowel in its last word is returned as it is.
String tvApplyTone(String text, int tone) {
  for (var i = text.length - 1; i >= 0; i--) {
    final c = text[i];
    if (c == ' ') return text;
    final lower = c.toLowerCase();
    final (base, current) = _plain[lower] ?? (lower, -1);
    final marks = _toned[base];
    if (marks == null) continue;
    final next = current == tone ? base : marks[tone];
    final out = c == lower ? next : next.toUpperCase();
    return text.replaceRange(i, i + 1, out);
  }
  return text;
}

/// The on-screen keyboard: letters, digits, space, delete, clear and Search; in Vietnamese also the extra letters and
/// the tone marks. It holds no text of its own: [text] is what is typed, [onChanged] gets the new text, [onSearch] runs
/// the search. The remote moves over it like over any grid; OK presses a key.
class TvKeyboard extends StatelessWidget {
  const TvKeyboard({
    super.key,
    required this.onChanged,
    required this.onSearch,
    required this.text,
    this.entryNode,
  });

  final ValueChanged<String> onChanged;
  final VoidCallback onSearch;
  final String text;

  /// Given to the first key, so that a page can put focus on the keyboard.
  final FocusNode? entryNode;

  static const _unit = 70.0;
  static const _columns = 9;
  static const width = _unit * _columns;

  static const _letters = 'abcdefghijklmnopqrstuvwxyz0123456789';
  static const _vietnamese = ['ă', 'â', 'đ', 'ê', 'ô', 'ơ', 'ư'];

  @override
  Widget build(BuildContext context) {
    final vi = S.current == 'vi';
    final rows = <List<Widget>>[];
    for (var i = 0; i < _letters.length; i += _columns) {
      rows.add([
        for (var j = i; j < i + _columns; j++)
          _letter(_letters[j], first: j == 0),
      ]);
    }
    if (vi) {
      rows.add([for (final l in _vietnamese) _letter(l)]);
      rows.add([
        for (var t = 0; t < 5; t++)
          _KeyButton(
            keyName: 'tone-$t',
            onSelect: () => onChanged(tvApplyTone(text, t)),
            child: Text(tvToneMarks[t]),
          ),
      ]);
    }
    rows.add([
      _KeyButton(
        keyName: 'space',
        flex: 3,
        onSelect: () => onChanged('$text '),
        child: const Icon(Icons.space_bar_rounded),
      ),
      _KeyButton(
        keyName: 'delete',
        flex: 2,
        onSelect: () => onChanged(
          text.isEmpty ? text : String.fromCharCodes(text.runes.toList()..removeLast()),
        ),
        child: const Icon(Icons.backspace_outlined),
      ),
      _KeyButton(
        keyName: 'clear',
        flex: 2,
        onSelect: () => onChanged(''),
        child: Text(S.tvClear, maxLines: 1),
      ),
      _KeyButton(
        keyName: 'search',
        flex: 2,
        accent: true,
        onSelect: onSearch,
        child: const Icon(Icons.search_rounded),
      ),
    ]);
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final row in rows) Row(mainAxisSize: MainAxisSize.min, children: row),
        ],
      ),
    );
  }

  Widget _letter(String l, {bool first = false}) => _KeyButton(
    keyName: l,
    focusNode: first ? entryNode : null,
    onSelect: () => onChanged('$text$l'),
    child: Text(l),
  );
}

class _KeyButton extends StatelessWidget {
  const _KeyButton({
    required this.keyName,
    required this.onSelect,
    required this.child,
    this.flex = 1,
    this.accent = false,
    this.focusNode,
  });

  final String keyName;
  final VoidCallback onSelect;
  final Widget child;
  final int flex;
  final bool accent;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: TvKeyboard._unit * flex,
      height: 60,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: TvFocusable(
          key: ValueKey('key-$keyName'),
          focusNode: focusNode,
          onSelect: onSelect,
          onKeyEvent: tvLeftInGrid,
          builder: (context, focused) => TvFocusFrame(
            focused: focused,
            radius: 10,
            child: ColoredBox(
              color: accent ? scheme.primaryContainer : scheme.surfaceContainerHigh,
              child: Center(
                child: DefaultTextStyle.merge(
                  style: Theme.of(context).textTheme.titleLarge,
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
