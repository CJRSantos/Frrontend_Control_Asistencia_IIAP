import 'package:flutter/material.dart';
import '../services/theme_service.dart';

class DashboardGreeting extends StatelessWidget {
  const DashboardGreeting({super.key, required this.name, required this.now});

  final String name;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final date = MaterialLocalizations.of(context).formatFullDate(now);
    final dateLabel = date[0].toUpperCase() + date.substring(1);
    final accent = ThemeService.primaryColor(context);
    final ink = Theme.of(context).colorScheme.onSurface;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(dateLabel, style: TextStyle(color: accent, fontSize: 12)),
              const SizedBox(height: 6),
              SizedBox(
                height: 30,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '¡Hola, $name!',
                    maxLines: 1,
                    style: TextStyle(
                      color: ink,
                      fontSize: 25,
                      height: 1.12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        CircleAvatar(
          radius: 20,
          backgroundColor: ThemeService.containerColor(context),
          child: Icon(Icons.waving_hand_rounded, color: accent, size: 22),
        ),
      ],
    );
  }
}
