import 'package:control_asistencia/services/theme_service.dart';
import 'package:control_asistencia/widgets/app_snack_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double contrast(Color a, Color b) {
  final first = a.computeLuminance();
  final second = b.computeLuminance();
  return first > second
      ? (first + 0.05) / (second + 0.05)
      : (second + 0.05) / (first + 0.05);
}

void main() {
  test('Notice accents stay readable across all app palettes', () {
    for (final accent in AppAccentColor.values) {
      for (final dark in [false, true]) {
        final surface = accent.cardBgOf(dark);
        final primary = accent.primaryOf(dark);
        final iconBackdrop = Color.alphaBlend(
          primary.withValues(alpha: 0.16),
          surface,
        );
        final icon = ThemeService.ensureContrast(primary, iconBackdrop);
        final notice = AppSnackBar(
          content: const Text('Aviso'),
          backgroundColor: primary,
        );
        expect(contrast(icon, iconBackdrop), greaterThanOrEqualTo(4.5));
        expect(
          contrast(Colors.white, notice.backgroundColor!),
          greaterThanOrEqualTo(4.5),
        );
      }
    }
  });
}
