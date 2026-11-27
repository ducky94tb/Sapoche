import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/widgets/motion.dart';

/// The OK button of a remote or a game pad.
bool isOkKey(LogicalKeyboardKey key) =>
    key == LogicalKeyboardKey.select ||
    key == LogicalKeyboardKey.enter ||
    key == LogicalKeyboardKey.numpadEnter ||
    key == LogicalKeyboardKey.gameButtonA;

/// The Back button.
bool isBackKey(LogicalKeyboardKey key) =>
    key == LogicalKeyboardKey.goBack || key == LogicalKeyboardKey.escape;

/// Something the remote can land on: focus it and OK (or a tap) runs [onSelect]. Other keys go to [onKeyEvent];
/// a key it leaves unhandled travels up to whoever holds the screen (the shell opens the menu on ←).
class TvFocusable extends StatefulWidget {
  const TvFocusable({
    super.key,
    required this.builder,
    this.focusNode,
    this.onSelect,
    this.onKeyEvent,
    this.onFocusChange,
    this.autofocus = false,
  });

  final Widget Function(BuildContext context, bool focused) builder;
  final FocusNode? focusNode;
  final bool autofocus;
  final VoidCallback? onSelect;
  final FocusOnKeyEventCallback? onKeyEvent;
  final ValueChanged<bool>? onFocusChange;

  @override
  State<TvFocusable> createState() => _TvFocusableState();
}

class _TvFocusableState extends State<TvFocusable> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: widget.focusNode,
    autofocus: widget.autofocus,
    onFocusChange: (focused) {
      setState(() => _focused = focused);
      widget.onFocusChange?.call(focused);
    },
    onKeyEvent: (node, event) {
      if (widget.onSelect != null && isOkKey(event.logicalKey)) {
        if (event is KeyDownEvent) widget.onSelect!();
        return KeyEventResult.handled;
      }
      return widget.onKeyEvent?.call(node, event) ?? KeyEventResult.ignored;
    },
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onSelect,
      child: widget.builder(context, _focused),
    ),
  );
}

/// What a focused thing looks like: 8% bigger with a 3 px outline in the accent colour, over 120 ms.
class TvFocusFrame extends StatelessWidget {
  const TvFocusFrame({
    super.key,
    required this.focused,
    required this.child,
    this.radius = 8,
  });

  final bool focused;
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) => AnimatedScale(
    scale: focused ? 1.08 : 1,
    duration: Motion.of(context, 120),
    child: AnimatedContainer(
      duration: Motion.of(context, 120),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: focused
              ? Theme.of(context).colorScheme.primary
              : Colors.transparent,
          width: 3,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(radius)),
      child: child,
    ),
  );
}

/// A button of a TV dialog ("Leave Sapoche?", the questions of Settings). The focused one is filled and outlined in the
/// accent colour like the menu, so the remote always shows which answer OK gives; the others keep a quiet outline.
class TvDialogButton extends StatelessWidget {
  const TvDialogButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.autofocus = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool autofocus;

  /// What the button looks like, focused or not.
  static BoxDecoration decoration(
    ColorScheme scheme, {
    required bool focused,
  }) => BoxDecoration(
    color: focused ? scheme.primaryContainer : Colors.transparent,
    borderRadius: BorderRadius.circular(24),
    // The same width either way, so that the label does not move when focus comes
    border: Border.all(
      color: focused ? scheme.primary : scheme.outlineVariant,
      width: 3,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return TvFocusable(
      autofocus: autofocus,
      onSelect: onPressed,
      builder: (context, focused) => Semantics(
        button: true,
        child: AnimatedContainer(
          duration: Motion.of(context, 120),
          // Sized by its label (an alignment would stretch it and stack the answers)
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          decoration: decoration(scheme, focused: focused),
          child: Text(
            label,
            style: theme.textTheme.labelLarge?.copyWith(
              color: focused ? scheme.onPrimaryContainer : scheme.onSurface,
              fontWeight: focused ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

/// ← on a thing at the left edge of a page is the shell's to open the menu with; anywhere else it moves focus. Pages
/// whose things sit in a grid give this to [TvFocusable.onKeyEvent] so that ← moves to the neighbour when there is one.
KeyEventResult tvLeftInGrid(FocusNode node, KeyEvent event) {
  if (event is KeyUpEvent || event.logicalKey != LogicalKeyboardKey.arrowLeft) {
    return KeyEventResult.ignored;
  }
  return node.focusInDirection(TraversalDirection.left)
      ? KeyEventResult.handled
      : KeyEventResult.ignored;
}
