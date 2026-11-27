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

/// The vowels that carry a mark of their own (a hat, a breve or a horn): a tone goes on them first.
const _marked = 'ăâêôơư';

/// Puts tone [tone] (0 sắc, 1 huyền, 2 hỏi, 3 ngã, 4 nặng) on the last word of [text], where Vietnamese puts it (the
/// modern style, as in hoà, khoẻ, thuỷ):
///  * the u of "qu" and the i of "gi" before another vowel belong to the consonant (quá, già);
///  * a vowel with a mark of its own (ă â ê ô ơ ư) takes it, ơ in ươ (mửa, người);
///  * else, with a consonant after the vowels, the last vowel (toán);
///  * else two vowels: the first (hỏi, này), but the second of oa, oe and uy (hoà, khoẻ, thuỷ); three: the middle one
///    (ngoài, khuỷu).
/// A word that has the tone already loses it (the key works both ways); one with another tone takes the new one in its
/// place. Upper and lower case stay. Text without a vowel in its last word is returned as it is.
String tvApplyTone(String text, int tone) {
  final start = text.lastIndexOf(' ') + 1;
  final word = text.substring(start);
  // The word without its tone, letter by letter, and the tone it had
  var had = -1;
  final plain = <String>[];
  for (final c in word.split('')) {
    final lower = c.toLowerCase();
    final found = _plain[lower];
    if (found == null) {
      plain.add(c);
      continue;
    }
    if (had < 0) had = found.$2;
    plain.add(c == lower ? found.$1 : found.$1.toUpperCase());
  }
  final at = _tonePlace(plain.map((c) => c.toLowerCase()).toList());
  if (at == null) return text;
  if (had != tone) {
    final base = plain[at].toLowerCase();
    final marked = _toned[base]![tone];
    plain[at] = plain[at] == base ? marked : marked.toUpperCase();
  }
  return text.replaceRange(start, text.length, plain.join());
}

/// Where in [letters] (lower case, without tone) the tone goes; null when there is no vowel.
int? _tonePlace(List<String> letters) {
  bool vowel(int i) => _toned.containsKey(letters[i]);
  // The last vowels together: the last syllable's
  var end = letters.length;
  while (end > 0 && !vowel(end - 1)) {
    end--;
  }
  if (end == 0) return null;
  var first = end - 1;
  while (first > 0 && vowel(first - 1)) {
    first--;
  }
  // qu, and gi before another vowel: the u and the i are the consonant's
  if (end - first > 1 && first > 0) {
    final before = letters[first - 1];
    if ((before == 'q' && letters[first] == 'u') || (before == 'g' && letters[first] == 'i')) first++;
  }
  for (var i = end - 1; i >= first; i--) {
    if (_marked.contains(letters[i])) return i;
  }
  final closed = end < letters.length;
  final count = end - first;
  if (closed || count == 1) return end - 1;
  if (count == 2) {
    final pair = letters[first] + letters[first + 1];
    // Modern style: hoà, khoẻ, thuỷ (the old style writes hòa, khỏe, thủy)
    return const {'oa', 'oe', 'uy'}.contains(pair) ? first + 1 : first;
  }
  return first + 1;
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
