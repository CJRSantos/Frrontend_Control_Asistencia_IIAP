import 'package:control_asistencia/models/event_model.dart';
import 'package:control_asistencia/models/user_model.dart';
import 'package:control_asistencia/screens/events/event_detail_screen.dart';
import 'package:control_asistencia/services/storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Only participants can confirm their own event attendance',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final previous = StorageService.currentUser;
    addTearDown(() => StorageService.currentUserNotifier.value = previous);
    final now = DateTime.now();
    final event = EventModel(
      id: 'event',
      title: 'Reunión',
      description: '',
      location: 'Auditorio',
      startDate: now.add(const Duration(hours: 1)),
      endDate: now.add(const Duration(hours: 2)),
      type: EventType.REUNION,
      createdById: 'organizer',
      createdByName: 'Organizador',
      createdByRole: 'ADMIN',
      createdAt: now,
      requiresAttendance: true,
    );
    for (final role in UserRole.values) {
      StorageService.currentUserNotifier.value = UserModel(
        id: 'participant',
        email: 'test@example.org',
        fullName: 'Participante',
        role: role,
      );
      await tester.pumpWidget(MaterialApp(
        home: EventDetailScreen(key: ValueKey(role), event: event),
      ));
      final admin = const [
        UserRole.ADMIN,
        UserRole.SUPERADMIN,
        UserRole.ADMIN_EVENTO
      ].contains(role);
      expect(find.text('Confirmar Asistencia'),
          admin ? findsNothing : findsOneWidget,
          reason: role.name);
      if (role == UserRole.ADMIN) {
        expect(find.byTooltip('Editar evento'), findsOneWidget);
        expect(find.byTooltip('Eliminar evento'), findsOneWidget);
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
