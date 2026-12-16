import 'package:flutter/material.dart';

import '../services/theme_service.dart';

class DashboardQrCard extends StatelessWidget {
  const DashboardQrCard({
    super.key,
    required this.title,
    required this.description,
    required this.icon,
    required this.action,
    required this.onPressed,
  });

  final String title;
  final String description;
  final IconData icon;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final accent = ThemeService.primaryColor(context);
    final ink = ThemeData.estimateBrightnessForColor(accent) == Brightness.dark
        ? Colors.white
        : const Color(0xFF102027);
    return Material(
      color: accent,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        excludeFromSemantics: true,
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(title,
                        style: TextStyle(
                          color: ink,
                          fontSize: 24,
                          height: 1.12,
                          fontWeight: FontWeight.w800,
                        )),
                  ),
                  const SizedBox(width: 10),
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: ink.withValues(alpha: 0.14),
                    child: Icon(icon, color: ink),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(description,
                  style: TextStyle(
                      color: ink.withValues(alpha: 0.9),
                      fontSize: 14,
                      height: 1.4)),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: onPressed,
                icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                label: Text(action),
                style: FilledButton.styleFrom(
                  foregroundColor: ink == Colors.white ? accent : ink,
                  backgroundColor: Colors.white,
                  minimumSize: const Size(0, 48),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
