import 'package:flutter/material.dart';

import '../models/user_model.dart';
import '../services/connectivity_service.dart';
import 'app_cached_avatar.dart';

class DashboardUserHeader extends StatelessWidget {
  const DashboardUserHeader({
    super.key,
    required this.user,
    this.onAvatarTap,
    this.subtitle,
    this.isOnline,
    this.offlineLabel = 'Sin conexión',
  });

  final UserModel user;
  final VoidCallback? onAvatarTap;
  final String? subtitle;
  final bool? isOnline;
  final String offlineLabel;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final role = subtitle ??
        (user.role == UserRole.ADMIN_EVENTO
            ? 'Admin Evento'
            : user.office.isNotEmpty ? user.office : 'Supervisor de Turno');

    return Row(
      children: [
        AppCachedAvatar(
          imageUrl: user.photoUrl,
          name: user.fullName,
          size: 44,
          backgroundColor: const Color(0xFF0E6868),
          textColor: Colors.white,
          borderRadius: BorderRadius.circular(22),
          onTap: onAvatarTap,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                user.fullName,
                style: TextStyle(
                  color: isDark ? Colors.white : const Color(0xFF111827),
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                role,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isDark
                      ? const Color(0xFFB7C3C8)
                      : const Color(0xFF334155),
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: ConnectivityService.isOnlineNotifier,
          builder: (context, hasNetwork, _) {
            final online = isOnline ?? hasNetwork;
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color:
                    online ? const Color(0xFFD1F4E3) : const Color(0xFFFEE2E2),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.circle,
                    size: 8,
                    color: online
                        ? const Color(0xFF087443)
                        : const Color(0xFFB91C1C),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    online ? 'En línea' : offlineLabel,
                    style: TextStyle(
                      fontSize: 11,
                      color: online
                          ? const Color(0xFF075B37)
                          : const Color(0xFF991B1B),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}
