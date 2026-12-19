import 'package:control_asistencia/models/event_model.dart';
import 'package:control_asistencia/screens/tabs/event_manager_home.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 18, 12);
  final event = EventModel.fromJson({
    'id': 'assigned',
    'manager_ids': 'manager,another',
    'start_date': '2026-12-17T11:00:00',
    'end_date': '2026-12-18T14:00:00',
    'attendees': [
      {'id': 'one', 'registered_at': '2026-12-17T12:00:00'},
      {'id': 'two', 'registeredAt': '2026-12-18T00:00:00'},
    ],
  });
  test('Counts only assigned events and registrations today', () {
    final data = ManagerSummary([
      event,
      event,
      event.copyWith(id: 'other', managerIds: ['other']),
      event.copyWith(id: 'cancelled', status: EventStatus.CANCELLED),
      event.copyWith(id: 'done', status: EventStatus.COMPLETED, endDate: now),
      event.copyWith(
          id: 'future',
          startDate: DateTime(2026, 12, 19),
          endDate: DateTime(2026, 12, 20),
          attendees: [],
          attendeesCount: 0)
    ], 'manager', now);
    expect(data.active, 1);
    expect(data.today, 2);
    expect(data.validated, 2);
    expect(ManagerSummary([event], 'other', now).validated, 0);
  });
  test('Missing timestamps and partial lists are not counted as today', () {
    final incomplete = EventAttendeeModel.fromJson({'id': 'missing'});
    expect(
        ManagerSummary([
          event.copyWith(attendees: [incomplete], attendeesCount: 1)
        ], 'manager', now)
            .validated,
        isNull);
    expect(
        ManagerSummary([event.copyWith(attendeesCount: 3)], 'manager', now)
            .validated,
        isNull);
  });
}
