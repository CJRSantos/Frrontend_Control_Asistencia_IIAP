import '../../services/event_qr_code.dart';
import '../events/event_certificate_modal.dart';
import '../events/manual_attendee_modal.dart';
import 'package:flutter/material.dart';
import '../../models/event_model.dart';
import '../../models/user_model.dart';
import '../../services/connectivity_service.dart';
import '../../services/event_service.dart';
import '../../services/theme_service.dart';
import '../../widgets/dashboard_user_header.dart';
import '../events/event_detail_screen.dart';
import '../events/event_qr_generator_screen.dart';
import '../qr/qr_scanner_screen.dart';

class ManagerSummary {
  final List<EventModel> assigned;
  final DateTime now;
  ManagerSummary(List<EventModel> events, String userId, this.now)
      : assigned = {
          for (final e in events)
            if (e.assignedTo(userId) && e.status != EventStatus.CANCELLED)
              e.id: e
        }.values.toList();

  bool running(EventModel e) =>
      e.status != EventStatus.COMPLETED &&
      !now.isBefore(e.startDate) &&
      now.isBefore(e.endDate);
  int get active => assigned.where(running).length;
  int get today {
    final start = DateUtils.dateOnly(now);
    final end = DateTime(now.year, now.month, now.day + 1);
    return assigned
        .where((e) => e.startDate.isBefore(end) && e.endDate.isAfter(start))
        .length;
  }

  Iterable<(EventModel, EventAttendeeModel)> get registrations sync* {
    for (final e in assigned) {
      for (final a in e.attendees) {
        if (!a.pendingSync &&
            a.hasRegistrationTime &&
            DateUtils.isSameDay(a.registeredAt, now)) {
          yield (e, a);
        }
      }
    }
  }

  int? get validated => assigned.any((e) =>
          e.attendeesCount > e.attendees.length ||
          e.attendees.any((a) => !a.hasRegistrationTime))
      ? null
      : registrations.length;
}

String _clock(DateTime value) =>
    '${value.hour.toString().padLeft(2, "0")}:${value.minute.toString().padLeft(2, "0")}';

class EventManagerHome extends StatelessWidget {
  const EventManagerHome(
      {super.key,
      required this.user,
      required this.events,
      required this.now,
      required this.onAvatar,
      required this.onTab});
  final UserModel user;
  final List<EventModel> events;
  final DateTime now;
  final VoidCallback onAvatar;
  final ValueChanged<int> onTab;

  @override
  Widget build(BuildContext context) {
    final data = ManagerSummary(events, user.id, now);
    final theme = Theme.of(context);
    final accent = theme.brightness == Brightness.light
        ? const Color(0xff106566)
        : ThemeService.primaryColor(context);
    final date = MaterialLocalizations.of(context)
        .formatFullDate(now)
        .replaceFirst(RegExp(r' de [0-9]{4}$'), '');
    final shape = RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(21),
        side: BorderSide(color: ThemeService.cardBorder(context)));
    Widget panel(Widget content, int tab, {double inset = 18}) => Material(
        color: ThemeService.cardBg(context),
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
            onTap: () => onTab(tab),
            child: Padding(padding: EdgeInsets.all(inset), child: content)));
    void showQr() => Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => EventQrGeneratorScreen(
                initialEventId: data.assigned
                    .where((e) => data.running(e) && e.requiresAttendance)
                    .firstOrNull
                    ?.id)));
    return ListenableBuilder(
        listenable: Listenable.merge([
          ConnectivityService.isOnlineNotifier,
          EventService.eventsServerConfirmedNotifier
        ]),
        builder: (context, _) {
          final confirmed = EventService.eventsServerConfirmedNotifier.value;
          final online = ConnectivityService.isOnline && confirmed == true;
          final known = confirmed == true || events.isNotEmpty;
          final status = online
              ? 'Conectado al servidor ·\nSincronización activa'
              : known
                  ? 'Mostrando eventos guardados'
                  : confirmed == null && ConnectivityService.isOnline
                      ? 'Consultando eventos…'
                      : 'Sin datos confirmados';
          Widget metric(String label, IconData icon, int? count, int tab) =>
              Expanded(
                  child: panel(
                      Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Expanded(
                                  child: Text(label,
                                      style: const TextStyle(fontSize: 12))),
                              Icon(icon, size: 16, color: accent)
                            ]),
                            const SizedBox(height: 7),
                            Text(
                                known && count != null
                                    ? count.toString().padLeft(2, '0')
                                    : '—',
                                style: TextStyle(
                                    fontSize: 21,
                                    fontWeight: FontWeight.w800,
                                    color: tab == 2 ? accent : null,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures()
                                    ]))
                          ]),
                      tab,
                      inset: 15));
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DashboardUserHeader(
                    user: user,
                    subtitle: 'Gestor de Eventos',
                    onAvatarTap: onAvatar,
                    isOnline: online,
                    offlineLabel: ConnectivityService.isOnline
                        ? 'Sin confirmar'
                        : 'Sin conexión'),
                const Divider(height: 32),
                Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
                    decoration: BoxDecoration(
                        color: ThemeService.containerColor(context)
                            .withValues(alpha: .45),
                        borderRadius: BorderRadius.circular(16)),
                    child: Row(children: [
                      Icon(
                          online
                              ? Icons.cloud_done_outlined
                              : Icons.cloud_queue,
                          size: 18,
                          color: accent),
                      const SizedBox(width: 8),
                      Expanded(
                          child: Text(status,
                              style: const TextStyle(fontSize: 12))),
                      Text(_clock(now), style: const TextStyle(fontSize: 12))
                    ])),
                const SizedBox(height: 18),
                panel(
                    Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                    child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                      Text(
                                          date[0].toUpperCase() +
                                              date.substring(1),
                                          style: TextStyle(
                                              color: accent, fontSize: 12)),
                                      const SizedBox(height: 6),
                                      const Text('¡Hola, Gestor\nde Eventos!',
                                          style: TextStyle(
                                              fontSize: 25,
                                              height: 1.15,
                                              fontWeight: FontWeight.w800))
                                    ])),
                                Container(
                                    padding: const EdgeInsets.all(9),
                                    decoration: BoxDecoration(
                                        color: accent.withValues(alpha: .15),
                                        borderRadius:
                                            BorderRadius.circular(14)),
                                    child: Icon(Icons.support_agent,
                                        size: 21, color: accent))
                              ]),
                          const SizedBox(height: 15),
                          const Text(
                              'Apoyas al Administrador de Eventos en el control de acceso, escaneo de QR y validación de asistentes en sala.',
                              style: TextStyle(fontSize: 14, height: 1.4)),
                          const Divider(height: 27),
                          Row(children: [
                            const Icon(Icons.event_available_outlined,
                                size: 16),
                            const SizedBox(width: 6),
                            const Expanded(
                                child: Text('Eventos asignados',
                                    style: TextStyle(fontSize: 12))),
                            Text(
                                !known
                                    ? '—'
                                    : data.active == 1
                                        ? '1 activo'
                                        : '${data.active} activos',
                                style: const TextStyle(fontSize: 12))
                          ])
                        ]),
                    1),
                const SizedBox(height: 18),
                Material(
                    color: const Color(0xff106566),
                    borderRadius: BorderRadius.circular(22),
                    child: Padding(
                        padding: const EdgeInsets.all(22),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Expanded(
                                        child: Text('Validar acceso\ncon QR',
                                            style: TextStyle(
                                                color: Colors.white,
                                                fontSize: 23,
                                                fontWeight: FontWeight.w800,
                                                height: 1.15))),
                                    IconButton.filled(
                                        tooltip:
                                            'Escanear QR de evento o asistente',
                                        style: IconButton.styleFrom(
                                            backgroundColor:
                                                const Color(0xff00494b),
                                            foregroundColor: Colors.white,
                                            shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(17))),
                                        onPressed: () => _scan(context, user),
                                        icon: const Icon(
                                            Icons.qr_code_scanner_rounded))
                                  ]),
                              const SizedBox(height: 7),
                              const Text(
                                  'Muestra el código QR del evento asignado o valida el ingreso de los participantes al instante.',
                                  style: TextStyle(
                                      color: Color(0xffd2f5fa),
                                      fontSize: 14,
                                      height: 1.4)),
                              const SizedBox(height: 19),
                              FilledButton.icon(
                                  onPressed: showQr,
                                  style: FilledButton.styleFrom(
                                      backgroundColor: Colors.white,
                                      foregroundColor: const Color(0xff00494b),
                                      minimumSize: const Size(0, 49)),
                                  icon: const Icon(Icons.qr_code_2, size: 18),
                                  label: const Text('Mostrar QR del evento'))
                            ]))),
                const SizedBox(height: 18),
                Row(children: [
                  const Expanded(
                      child: Text('Resumen de hoy',
                          style: TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 16))),
                  Text(
                      !known
                          ? '—'
                          : data.active > 0
                              ? 'En curso'
                              : 'Sin actividad en curso',
                      style: const TextStyle(fontSize: 12))
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  metric(
                      'Eventos asignados', Icons.event_outlined, data.today, 1),
                  const SizedBox(width: 14),
                  metric(
                      'Validados', Icons.how_to_reg_outlined, data.validated, 2)
                ]),
              ]);
        });
  }
}

void _detail(BuildContext context, EventModel event) => Navigator.push(context,
    MaterialPageRoute(builder: (_) => EventDetailScreen(event: event)));

Future<void> _scan(BuildContext context, UserModel user) async {
  final code = await Navigator.push<String>(
      context,
      MaterialPageRoute(
          builder: (_) =>
              const QrScannerScreen(target: ScanTarget.managerLookup)));
  if (code == null || !context.mounted) return;
  final events = await EventService.getEvents(forceRefresh: true);
  if (!context.mounted) return;
  final data = ManagerSummary(events, user.id, DateTime.now());
  final event = EventQrCode.resolve(data.assigned, code);
  final params = Uri.tryParse(code)?.queryParameters;
  if (params?['cert'] != null) {
    final target =
        data.assigned.where((e) => e.id == params?['id']).firstOrNull;
    if (target == null ||
        EventService.eventsServerConfirmedNotifier.value != true) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('No se pudo confirmar la asignación del evento.')));
      return;
    }
    final match =
        EventCertificateModal.matchRegistration(target, params!['cert']!);
    if (match == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content:
              Text('La constancia no coincide con los registros del evento.')));
      return;
    }
    await EventCertificateModal.show(context, event: target, attendee: match);
    return;
  }
  if (event != null) {
    _detail(context, event);
    return;
  }
  final matches = data.registrations.where((pair) {
    final a = pair.$2;
    return a.id == code ||
        a.userId == code ||
        a.documentNumber == code ||
        a.eventosRegistrationId == code;
  }).toList();
  final selected = await showModalBottomSheet<EventModel>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
              child: ListView(shrinkWrap: true, children: [
            ListTile(
                title: Text(matches.isEmpty
                    ? 'Sin coincidencias en los registros de hoy'
                    : 'Registros de hoy'),
                subtitle: Text(
                    EventService.eventsServerConfirmedNotifier.value == true
                        ? 'Consulta de asistencia'
                        : 'Datos locales sin confirmar')),
            if (RegExp(r'^\d{8}$').hasMatch(code))
              for (final e in data.assigned.where((e) =>
                  e.requiresAttendance &&
                  data.running(e) &&
                  !matches.any((pair) => pair.$1.id == e.id)))
                ListTile(
                  leading: const Icon(Icons.person_add_alt),
                  title: Text(e.title),
                  subtitle: const Text('Registrar con el DNI leído'),
                  onTap: () => Navigator.pop(sheet, e),
                ),
            for (final (e, a) in matches)
              ListTile(
                  title: Text(a.userName),
                  subtitle: Text('${e.title} · ${_clock(a.registeredAt)}'),
                  onTap: () {
                    Navigator.pop(sheet);
                    _detail(context, e);
                  })
          ])));
  if (selected != null && context.mounted) {
    await ManualAttendeeModal.show(context, event: selected, initialDni: code);
  }
}

class ManagerAttendeesTab extends StatelessWidget {
  final UserModel user;
  const ManagerAttendeesTab({super.key, required this.user});
  @override
  Widget build(BuildContext context) => SafeArea(
      child: ListenableBuilder(
          listenable: Listenable.merge([
            EventService.eventsNotifier,
            EventService.eventsServerConfirmedNotifier,
            ConnectivityService.isOnlineNotifier
          ]),
          builder: (context, _) {
            final events = EventService.eventsNotifier.value;
            final data = ManagerSummary(events, user.id, DateTime.now());
            final records = data.registrations.toList()
              ..sort((a, b) => b.$2.registeredAt.compareTo(a.$2.registeredAt));
            final confirmed =
                EventService.eventsServerConfirmedNotifier.value == true;
            return RefreshIndicator(
                onRefresh: () async {
                  await EventService.getEvents(forceRefresh: true);
                },
                child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverList.list(children: [
                        ListTile(
                            title: Text('Asistentes',
                                style:
                                    Theme.of(context).textTheme.headlineSmall),
                            trailing: IconButton(
                                tooltip: 'Escanear QR',
                                icon: const Icon(Icons.qr_code_scanner),
                                onPressed: () => _scan(context, user))),
                        if (!confirmed || !ConnectivityService.isOnline)
                          ListTile(
                              title: Text(events.isEmpty
                                  ? 'Sin datos confirmados'
                                  : 'Mostrando datos guardados')),
                        for (final e in data.assigned.where(
                            (e) => data.running(e) && e.requiresAttendance))
                          ListTile(
                              leading: const Icon(Icons.group_add_outlined),
                              title: Text(e.title),
                              subtitle:
                                  const Text('Ver o registrar asistentes'),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => _detail(context, e)),
                        const Divider(),
                        const ListTile(
                            title: Text('Validaciones de hoy',
                                style: TextStyle(fontWeight: FontWeight.bold))),
                        if (data.validated == null)
                          const ListTile(
                              title: Text(
                                  'Hay registros incompletos. Desliza para actualizar.'))
                        else if (records.isEmpty &&
                            (confirmed || events.isNotEmpty))
                          const ListTile(
                              title: Text('Sin validaciones registradas hoy.'))
                      ]),
                      SliverList.builder(
                          itemCount: records.length,
                          itemBuilder: (context, i) {
                            final (event, a) = records[i];
                            return ListTile(
                                leading: const Icon(Icons.how_to_reg),
                                title: Text(a.userName),
                                subtitle: Text(event.title),
                                trailing: Text(_clock(a.registeredAt)),
                                onTap: () => _detail(context, event));
                          })
                    ]));
          }));
}
