import 'dart:math';

import '../models/event_model.dart';
import '../models/user_model.dart';

class EventQrCode {
  EventQrCode()
      : issuedAt = DateTime.now(),
        reference = Random().nextInt(1000000).toString().padLeft(6, '0');

  final DateTime issuedAt;
  final String reference;

  static EventModel? resolve(Iterable<EventModel> events, String raw) {
    final code = raw.trim();
    if (code.isEmpty) return null;
    final uri = Uri.tryParse(code);
    final params = uri?.queryParameters;
    if (params?.containsKey('cert') == true) return null;
    final base = code.split('?').first;
    final id = params?['id'] ??
        params?['event_id'] ??
        params?['evento'] ??
        base.replaceFirst(RegExp(r'^IIAP-(EVT|EVENT)-'), '');
    if (id.isEmpty) return null;
    final matches = events.where((event) =>
        event.id.isNotEmpty &&
        !event.id.startsWith('evt_seed_') &&
        (event.id == id ||
            event.externalId == id ||
            event.qrCode == code ||
            event.qrCode == base ||
            event.qrCode == id ||
            'event_${event.id}' == base));
    return matches.length == 1 ? matches.first : null;
  }

  static String? defaultShiftFor(EventModel event, DateTime now) {
    final shifts = event.shifts.where((shift) => shift.enabled);
    if (shifts.isEmpty) return null;
    final preferred = switch (now.hour) {
      < 13 => 'manana',
      < 18 => 'tarde',
      _ => 'noche',
    };
    if (shifts.any((shift) => shift.name == preferred)) return preferred;
    if (shifts.any((shift) => shift.name == 'noche')) return 'noche';
    return shifts.first.name;
  }

  String payloadFor(EventModel event, {String? shift}) {
    final parameters = {
      't': issuedAt.millisecondsSinceEpoch.toString(),
      'nonce': reference,
      if (shift != null) 'shift': shift,
      'title': event.title,
      'loc': event.location,
      if (event.organizationalUnit case final unit? when unit.isNotEmpty)
        'organizational_unit': unit,
      'type': event.type.name,
      'start': event.startDate.millisecondsSinceEpoch.toString(),
      'end': event.endDate.millisecondsSinceEpoch.toString(),
    };
    final query = parameters.entries
        .map((entry) => '${entry.key}=${Uri.encodeComponent(entry.value)}')
        .join('&');
    return 'IIAP-EVT-${event.id}?$query';
  }

  static List<EventModel> eligibleEvents(
    Iterable<EventModel> events,
    UserModel user,
    DateTime now,
  ) {
    final unique = <String, EventModel>{
      for (final event in events)
        if (!event.pendingCreation &&
            !event.id.startsWith('evt_seed_') &&
            event.id.trim().isNotEmpty &&
            event.requiresAttendance &&
            event.status != EventStatus.CANCELLED &&
            event.status != EventStatus.COMPLETED &&
            event.endDate.isAfter(now) &&
            event.canUserManageEvent(user.id, user.role.name))
          event.id: event,
    };
    return unique.values.toList()
      ..sort((a, b) => a.startDate.compareTo(b.startDate));
  }
}
