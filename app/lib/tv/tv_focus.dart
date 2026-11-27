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
  });

  final Widget Function(BuildContext context, bool focused) builder;
  final FocusNode? focusNode;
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
