import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/tv/tv_focus.dart';

/// The label of the dialog button that has focus, or null when focus is not on one.
String? focusedDialogButton() => FocusManager.instance.primaryFocus?.context
    ?.findAncestorWidgetOfExactType<TvDialogButton>()
    ?.label;

/// How the dialog button with [label] is drawn.
BoxDecoration dialogButtonLook(WidgetTester tester, String label) =>
    tester
            .widget<AnimatedContainer>(
              find.descendant(
                of: find.widgetWithText(TvDialogButton, label),
                matching: find.byType(AnimatedContainer),
              ),
            )
            .decoration!
        as BoxDecoration;

/// [focused] has focus and looks it: filled and outlined in the accent colour, unlike [other].
void expectFocusedLook(WidgetTester tester, String focused, String other) {
  expect(focusedDialogButton(), focused);
  final scheme = Theme.of(
    tester.element(find.widgetWithText(TvDialogButton, focused)),
  ).colorScheme;
  final on = dialogButtonLook(tester, focused);
  final off = dialogButtonLook(tester, other);
  expect(on, isNot(off));
  expect(on.color, scheme.primaryContainer);
  expect(off.color, isNot(scheme.primaryContainer));
  expect((on.border! as Border).top.color, scheme.primary);
  expect((off.border! as Border).top.color, isNot(scheme.primary));
}
