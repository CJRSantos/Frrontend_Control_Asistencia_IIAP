import 'package:control_asistencia/models/event_model.dart';
import 'package:control_asistencia/models/user_model.dart';
import 'package:control_asistencia/screens/tabs/event_admin_home.dart';
import 'package:control_asistencia/services/event_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 9, 14);
  final user = UserModel(
    id: 'admin',
    email: 'admin@example.com',
    fullName: 'Administradora de prueba',
    role: UserRole.ADMIN_EVENTO,
  );

  EventModel event(String id, int start, int end, int count,
      {int day = 9, EventStatus status = EventStatus.UPCOMING}) {
    return EventModel(
      id: id,
      title: id,
      description: '',
      location: 'Auditorio',
      startDate: DateTime(2026, 12, day, start),
      endDate: DateTime(2026, 12, day, end),
      type: EventType.TALLER,
      createdById: user.id,
      createdByName: user.fullName,
      createdByRole: user.role.name,
      createdAt: now,
      status: status,
      attendeesCount: count,
    );
  }

  testWidgets('Counts event records and offers QR for eligible events',
      (tester) async {
    final confirmed = EventService.eventsServerConfirmedNotifier;
    final previous = confirmed.value;
    addTearDown(() => confirmed.value = previous);
    confirmed.value = true;
    List<EventModel>? qrEvents;

    Widget home(List<EventModel> events) {
      return MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: EventAdminHome(
              user: user,
              events: events,
              now: now,
              onAvatarTap: () {},
              onSelectEvent: (events) => qrEvents = events,
            ),
          ),
        ),
      );
    }

    await tester.pumpWidget(home([
      event('active', 13, 15, 18),
      event('ended', 8, 9, 7, status: EventStatus.COMPLETED),
      event('future', 8, 9, 5, day: 10),
      event('cancelled', 13, 15, 50, status: EventStatus.CANCELLED),
      event('next week', 8, 9, 60, day: 14),
    ]));
    expect(
        find.text('Tienes 3 eventos programados esta semana.'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('25'), findsOneWidget);
    expect(find.text('Auditorio'), findsOneWidget);
    final qrButton = find.ancestor(
      of: find.text('Generar QR de evento'),
      matching: find.byWidgetPredicate((widget) => widget is FilledButton),
    );
    await tester.ensureVisible(qrButton);
    await tester.tap(qrButton);
    expect(
        qrEvents?.map((event) => event.id), ['active', 'future', 'next week']);

    confirmed.value = false;
    await tester.pumpWidget(home([]));
    expect(find.text('—'), findsNWidgets(2));
    await tester.ensureVisible(qrButton);
    await tester.pumpAndSettle();
    await tester.tap(qrButton);
    expect(qrEvents, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
