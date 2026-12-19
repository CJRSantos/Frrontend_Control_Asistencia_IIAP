import 'package:control_asistencia/models/event_model.dart';
import 'package:control_asistencia/models/user_model.dart';
import 'package:control_asistencia/screens/events/event_certificate_modal.dart';
import 'package:control_asistencia/screens/events/events_list_screen.dart';
import 'package:control_asistencia/screens/tabs/event_manager_home.dart';
import 'package:control_asistencia/services/event_qr_code.dart';
import 'package:control_asistencia/services/event_service.dart';
import 'package:control_asistencia/services/storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime.now();
  final data = <String, dynamic>{
    'id': 'event-a',
    'title': 'Reunión operativa',
    'start_date': now.subtract(const Duration(hours: 1)).toIso8601String(),
    'end_date': now.add(const Duration(hours: 1)).toIso8601String(),
    'manager_ids': ['manager'],
    'requires_attendance': true,
    'attendees': [
      {'id': 'one', 'registered_at': now.toIso8601String(), 'user_id': 'one'},
      {
        'id': 'att_manual_1234567890123',
        'registered_at': now.toIso8601String()
      },
    ]
  };
  final event = EventModel.fromJson(data);
  test('Pending records are excluded from counts and certificates', () {
    expect(event.confirmedAttendeesCount, 1);
    expect(ManagerSummary([event], 'manager', now).validated, 1);
    for (final a in event.attendees) {
      final code = EventCertificateModal.verificationCode(event, a);
      expect(EventCertificateModal.matchRegistration(event, code),
          a.pendingSync ? isNull : equals(a));
    }
    expect(EventCertificateModal.matchRegistration(event, 'invalid'), isNull);
  });

  test('QR resolves exact event IDs without prefix matching', () {
    expect(
        EventQrCode.resolve([event], EventQrCode().payloadFor(event)), event);
    expect(
        EventQrCode.resolve(
            [event], 'https://example.org/registro.html?id=event-a'),
        event);
    expect(EventQrCode.resolve([event], 'IIAP-EVT-event-a2'), isNull);
    expect(EventQrCode.resolve([event], 'IIAP-EVT-event'), isNull);
    expect(
        EventQrCode.resolve(
            [event], 'https://example.org/?id=event-a&cert=bad'),
        isNull);
  });
  test('Missing event fields do not become facts', () {
    expect(event.location, isEmpty);
    expect(event.displayModality, isNull);
    expect(event.createdByName, isEmpty);
    expect(() => EventModel.fromJson({...data, 'start_date': null}),
        throwsFormatException);
  });
  testWidgets(
      'Manager agenda reacts to assignment, failed refresh and empty response',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final user = UserModel(
        id: 'manager',
        fullName: 'Gestor',
        email: 'manager@example.org',
        role: UserRole.GESTOR_EVENTO);
    StorageService.currentUserNotifier.value = user;
    final notifier = EventService.eventsNotifier;
    final confirmed = EventService.eventsServerConfirmedNotifier;
    addTearDown(() {
      StorageService.currentUserNotifier.value = null;
      notifier.value = [];
      confirmed.value = null;
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const MaterialApp(home: EventsListScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Agenda sin confirmar'), findsOneWidget);
    notifier.value = [
      event,
      event.copyWith(id: 'other', title: 'Privado', managerIds: ['different'])
    ];
    confirmed.value = true;
    await tester.pumpAndSettle();
    expect(find.text(event.title), findsOneWidget);
    expect(find.text('Privado'), findsNothing);
    expect(find.text('1 evento'), findsOneWidget);
    expect(find.text('1 asistente'), findsOneWidget);
    confirmed.value = false;
    await tester.pump();
    expect(find.text('Mostrando datos guardados'), findsOneWidget);
    confirmed.value = true;
    notifier.value = [];
    await tester.pumpAndSettle();
    expect(find.text('Aún no tienes eventos asignados'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
