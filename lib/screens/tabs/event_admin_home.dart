import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/event_model.dart';
import '../../models/user_model.dart';
import '../../services/connectivity_service.dart';
import '../../services/event_qr_code.dart';
import '../../services/event_service.dart';
import '../../services/theme_service.dart';
import '../../widgets/dashboard_user_header.dart';

class EventAdminHome extends StatelessWidget {
  const EventAdminHome({
    super.key,
    required this.user,
    required this.events,
    required this.now,
    required this.onAvatarTap,
    required this.onSelectEvent,
  });

  final UserModel user;
  final List<EventModel> events;
  final DateTime now;
  final VoidCallback onAvatarTap;
  final ValueChanged<List<EventModel>> onSelectEvent;

  @override
  Widget build(BuildContext context) {
    final summary = _summarize(now);
    final localization = MaterialLocalizations.of(context);
    final date = localization.formatFullDate(now);
    final dateLabel = date[0].toUpperCase() + date.substring(1);
    final clock = localization.formatTimeOfDay(
      TimeOfDay.fromDateTime(now),
      alwaysUse24HourFormat: true,
    );
    final accent = ThemeService.primaryColor(context);
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    final muted = theme.colorScheme.onSurfaceVariant;
    final onAccent =
        ThemeData.estimateBrightnessForColor(accent) == Brightness.dark
            ? Colors.white
            : const Color(0xFF102027);

    return ListenableBuilder(
      listenable: Listenable.merge([
        ConnectivityService.isOnlineNotifier,
        EventService.eventsServerConfirmedNotifier,
      ]),
      builder: (context, _) {
        final hasNetwork = ConnectivityService.isOnline;
        final serverConfirmed =
            EventService.eventsServerConfirmedNotifier.value;
        final online = hasNetwork && serverConfirmed == true;
        final hasData = serverConfirmed == true || events.isNotEmpty;
        final status = online
            ? 'Conectado al servidor ·\nEventos sincronizados'
            : hasNetwork && serverConfirmed == null
                ? 'Consultando eventos…'
                : (events.isNotEmpty
                    ? 'Mostrando eventos guardados'
                    : 'Eventos sin confirmar');
        final weeklyCount = summary.weeklyCount;
        final weeklyMessage = !hasData
            ? 'La agenda se mostrará cuando haya datos de eventos disponibles.'
            : switch (weeklyCount) {
                0 => 'No hay eventos programados esta semana.',
                1 => 'Tienes 1 evento programado esta semana.',
                _ => 'Tienes $weeklyCount eventos programados esta semana.',
              };

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DashboardUserHeader(
              user: user,
              subtitle: 'Administrador de Eventos',
              onAvatarTap: onAvatarTap,
              isOnline: online,
              offlineLabel: hasNetwork ? 'Sin confirmar' : 'Sin conexión',
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
              decoration: BoxDecoration(
                color: ThemeService.containerColor(context)
                    .withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                children: [
                  Icon(
                    online
                        ? Icons.cloud_done_outlined
                        : Icons.cloud_queue_rounded,
                    size: 18,
                    color: accent,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                      child: Text(status,
                          style: TextStyle(color: muted, fontSize: 12))),
                  const SizedBox(width: 8),
                  Text(clock, style: TextStyle(color: ink, fontSize: 12)),
                ],
              ),
            ),
            const SizedBox(height: 18),
            _surface(
              context,
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(dateLabel,
                                style: TextStyle(color: accent, fontSize: 12)),
                            const SizedBox(height: 6),
                            Text(
                              '¡Hola, Admin de Eventos!',
                              style: TextStyle(
                                color: ink,
                                fontSize: 24,
                                height: 1.12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      CircleAvatar(
                        radius: 20,
                        backgroundColor: ThemeService.containerColor(context),
                        child: Icon(Icons.waving_hand_rounded,
                            color: accent, size: 22),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(weeklyMessage,
                      style:
                          TextStyle(color: muted, fontSize: 14, height: 1.4)),
                  const SizedBox(height: 12),
                  const Divider(height: 1),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Icon(Icons.place_outlined, color: accent, size: 16),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          summary.venue ??
                              (hasData
                                  ? 'Sin sede registrada hoy'
                                  : 'Sede sin confirmar'),
                          style: TextStyle(color: muted, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                  color: accent, borderRadius: BorderRadius.circular(22)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Generar QR de evento',
                          style: TextStyle(
                            color: onAccent,
                            fontSize: 24,
                            height: 1.12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      CircleAvatar(
                        radius: 22,
                        backgroundColor: onAccent.withValues(alpha: 0.14),
                        child: Icon(Icons.qr_code_2_rounded, color: onAccent),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    summary.qrEvents.isEmpty
                        ? (hasData
                            ? 'No hay eventos vigentes para generar un QR.'
                            : 'Consulta la agenda para generar un QR.')
                        : 'Crea y comparte el código del evento para registrar la asistencia de sus participantes.',
                    style: TextStyle(
                        color: onAccent.withValues(alpha: 0.85),
                        fontSize: 14,
                        height: 1.4),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => onSelectEvent(summary.qrEvents),
                    icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                    label: const Text('Generar QR de evento'),
                    style: FilledButton.styleFrom(
                      foregroundColor: accent,
                      backgroundColor: Colors.white,
                      disabledForegroundColor: onAccent,
                      disabledBackgroundColor: onAccent.withValues(alpha: 0.14),
                      minimumSize: const Size(0, 48),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Text('Resumen de hoy',
                style: TextStyle(
                    color: ink, fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                    child: _metric(
                        context,
                        'Eventos activos',
                        Icons.event_available_outlined,
                        hasData ? summary.activeCount : null)),
                const SizedBox(width: 12),
                Expanded(
                    child: _metric(context, 'Asistentes', Icons.groups_outlined,
                        hasData ? summary.attendees : null)),
              ],
            ),
            const SizedBox(height: 12),
          ],
        );
      },
    );
  }

  ({
    int weeklyCount,
    int activeCount,
    int attendees,
    String? venue,
    List<EventModel> qrEvents,
  }) _summarize(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final weekStart = DateTime(now.year, now.month, now.day - now.weekday + 1);
    final weekEnd =
        DateTime(weekStart.year, weekStart.month, weekStart.day + 7);
    var weeklyCount = 0;
    var activeCount = 0;
    var attendees = 0;
    final venues = <String>{};

    for (final event in events) {
      if (event.status == EventStatus.CANCELLED) continue;
      if (!event.startDate.isBefore(weekStart) &&
          event.startDate.isBefore(weekEnd)) {
        weeklyCount++;
      }
      if (event.startDate.isBefore(tomorrow) && event.endDate.isAfter(today)) {
        attendees += math.max(event.attendeesCount, event.attendees.length);
        final location = event.location.trim();
        if (location.isNotEmpty) venues.add(location);
      }
      if (event.status == EventStatus.COMPLETED ||
          !event.endDate.isAfter(now)) {
        continue;
      }
      if (!event.startDate.isAfter(now)) activeCount++;
    }

    return (
      weeklyCount: weeklyCount,
      activeCount: activeCount,
      attendees: attendees,
      venue: switch (venues.length) {
        0 => null,
        1 => venues.first,
        _ => '${venues.length} sedes de eventos hoy',
      },
      qrEvents: EventQrCode.eligibleEvents(events, user, now),
    );
  }

  Widget _surface(BuildContext context,
      {required EdgeInsets padding, required Widget child}) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: ThemeService.cardBg(context),
        border: Border.all(color: ThemeService.cardBorder(context)),
        borderRadius: BorderRadius.circular(20),
      ),
      child: child,
    );
  }

  Widget _metric(
      BuildContext context, String label, IconData icon, int? value) {
    final colors = Theme.of(context).colorScheme;
    return _surface(
      context,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                  child: Text(label,
                      style: TextStyle(
                          color: colors.onSurfaceVariant, fontSize: 12))),
              const SizedBox(width: 4),
              Icon(icon, color: ThemeService.primaryColor(context), size: 16),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value?.toString() ?? '—',
            style: TextStyle(
                color: colors.onSurface,
                fontSize: 21,
                fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}
