import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/theme/palette.dart';
import 'package:sapoche/theme/theme.dart';

void main() {
  // Every style takes the palette's text colour: one left to Flutter's default is black, and unreadable on the dark look
  // (the sign-in code on the TV was black on black).
  for (final (name, palette) in [('dark', Palette.dark), ('light', Palette.light)]) {
    test('every text style of the $name look is in the text colour of the palette', () {
      final text = buildTheme(palette).textTheme;
      final styles = {
        'displayLarge': text.displayLarge,
        'displayMedium': text.displayMedium,
        'displaySmall': text.displaySmall,
        'headlineLarge': text.headlineLarge,
        'headlineMedium': text.headlineMedium,
        'headlineSmall': text.headlineSmall,
        'titleLarge': text.titleLarge,
        'titleMedium': text.titleMedium,
        'titleSmall': text.titleSmall,
        'bodyLarge': text.bodyLarge,
        'bodyMedium': text.bodyMedium,
        'bodySmall': text.bodySmall,
        'labelLarge': text.labelLarge,
        'labelMedium': text.labelMedium,
        'labelSmall': text.labelSmall,
      };
      final allowed = {palette.text, palette.textSecondary, palette.textTertiary};
      for (final MapEntry(:key, :value) in styles.entries) {
        expect(allowed, contains(value?.color), reason: '$key is ${value?.color}');
      }
    });
  }
}
