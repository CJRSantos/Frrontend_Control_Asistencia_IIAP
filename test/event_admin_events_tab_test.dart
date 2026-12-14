import 'package:control_asistencia/models/event_model.dart';
import 'package:control_asistencia/models/user_model.dart';
import 'package:control_asistencia/screens/events/event_qr_generator_screen.dart';
import 'package:control_asistencia/screens/tabs/event_admin_events_tab.dart';
import 'package:control_asistencia/services/connectivity_service.dart';
import 'package:control_asistencia/services/event_service.dart';
import 'package:control_asistencia/services/storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Renders real events, filters, counts and QR/detail actions',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final previousUser = StorageService.currentUser;
    final previousEvents = EventService.eventsNotifier.value;
    final previousOnline = ConnectivityService.isOnline;
    addTearDown(() {
      StorageService.currentUserNotifier.value = previousUser;
      EventService.eventsNotifier.value = previousEvents;
      ConnectivityService.isOnlineNotifier.value = previousOnline;
    });

    final admin = UserModel(
      id: 'admin-evt-1',
      email: 'eventos@iiap.gob.pe',
      fullName: 'Admin Eventos',
      role: UserRole.ADMIN_EVENTO,
    );
    final now = DateTime.now();

    final active = EventModel(
      id: 'evt-active',
      title: 'Town Hall Q4',
      description: 'Reunión general',
      location: 'Auditorio Principal',
      startDate: now.subtract(const Duration(minutes: 30)),
      endDate: now.add(const Duration(hours: 1)),
      type: EventType.REUNION,
      modality: EventModality.hibrido,
      createdById: admin.id,
      createdByName: admin.fullName,
      createdByRole: admin.role.name,
      createdAt: now,
      attendeesCount: 64,
    );
    final upcoming = EventModel(
      id: 'evt-upcoming',
      title: 'Taller de Primeros Auxilios',
      description: 'Capacitación presencial',
      location: 'Sala B',
      startDate: now.add(const Duration(days: 1)),
      endDate: now.add(const Duration(days: 1, hours: 2)),
      type: EventType.TALLER,
      modality: EventModality.presencial,
      createdById: admin.id,
      createdByName: admin.fullName,
      createdByRole: admin.role.name,
      createdAt: now,
      attendeesCount: 28,
    );
    final finished = EventModel(
      id: 'evt-finished',
      title: 'Café & Networking',
      description: 'Sesión virtual',
      location: 'Google Meet',
      startDate: now.subtract(const Duration(days: 3)),
      endDate: now.subtract(const Duration(days: 3)).add(const Duration(hours: 1)),
      type: EventType.OTRO,
      modality: EventModality.virtual,
      createdById: admin.id,
      createdByName: admin.fullName,
      createdByRole: admin.role.name,
      createdAt: now.subtract(const Duration(days: 4)),
      status: EventStatus.COMPLETED,
      attendeesCount: 56,
    );

    StorageService.currentUserNotifier.value = admin;
    ConnectivityService.isOnlineNotifier.value = false;
    EventService.eventsNotifier.value = [finished, upcoming, active];

    await tester.pumpWidget(
      const MaterialApp(home: EventAdminEventsTab()),
    );
    await tester.pump();

    expect(find.text('Eventos'), findsOneWidget);
    expect(find.text('Gestión del administrador'), findsOneWidget);
    expect(find.text('Crear evento'), findsOneWidget);
    expect(find.text('Todos (3)'), findsOneWidget);
    expect(find.text('En curso'), findsNWidgets(2));
    expect(find.text('Próximos'), findsOneWidget);
    expect(find.text('Finalizados'), findsOneWidget);

    expect(find.text('Town Hall Q4'), findsOneWidget);
    expect(find.text('Taller de Primeros Auxilios'), findsOneWidget);
    expect(find.text('Café & Networking'), findsOneWidget);
    expect(find.text('64 asistentes validados'), findsOneWidget);
    expect(find.text('28 inscritos confirmados'), findsOneWidget);
    expect(find.text('56 asistentes registrados'), findsOneWidget);

    await tester.tap(find.text('Finalizados'));
    await tester.pump();
    expect(find.text('Café & Networking'), findsOneWidget);
    expect(find.text('Town Hall Q4'), findsNothing);

    final disabledQrButton = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Ver QR'),
        matching: find.byWidgetPredicate((widget) => widget is FilledButton),
      ),
    );
    expect(disabledQrButton.onPressed, isNull);

    await tester.tap(find.text('Todos (3)'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Auditorio');
    await tester.pump();
    expect(find.text('Town Hall Q4'), findsOneWidget);
    expect(find.text('Taller de Primeros Auxilios'), findsNothing);

    await tester.tap(find.text('Ver QR').first);
    await tester.pumpAndSettle();
    expect(find.byType(EventQrGeneratorScreen), findsOneWidget);
    expect(find.text('Town Hall Q4'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
