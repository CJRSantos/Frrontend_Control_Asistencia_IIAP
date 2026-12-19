import 'package:flutter/material.dart';

/// Ícono institucional QR del splash renovado.
class AppQrLogo extends StatelessWidget {
  final double size;

  const AppQrLogo({super.key, this.size = 48});

  static const Color brandTeal = Color(0xFF024546);

  @override
  Widget build(BuildContext context) {
    final outerRadius = (size * 0.265).clamp(7.0, 26.0);
    final innerSize = size * 0.67;
    final innerRadius = (innerSize * 0.30).clamp(5.0, 20.0);
    final iconSize = innerSize * 0.56;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: brandTeal,
        borderRadius: BorderRadius.circular(outerRadius),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.18),
          width: 1.2,
        ),
      ),
      alignment: Alignment.center,
      child: Container(
        width: innerSize,
        height: innerSize,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(innerRadius),
        ),
        alignment: Alignment.center,
        child: Icon(
          Icons.qr_code_2_rounded,
          size: iconSize,
          color: brandTeal,
        ),
      ),
    );
  }
}
