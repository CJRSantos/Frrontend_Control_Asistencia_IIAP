import 'package:flutter/material.dart';

import '../services/theme_service.dart';

/// Preserves each notice's tone while keeping the shared white text readable.
class AppSnackBar extends SnackBar {
  const AppSnackBar({
    super.key,
    required super.content,
    Color? backgroundColor,
    super.behavior,
    super.duration,
    super.shape,
    super.margin,
    super.padding,
    super.width,
    super.elevation,
  }) : _tone = backgroundColor;

  final Color? _tone;

  @override
  Color? get backgroundColor {
    final tone = _tone;
    return tone == null
        ? null
        : ThemeService.ensureContrast(tone.withValues(alpha: 1), Colors.white);
  }
}
