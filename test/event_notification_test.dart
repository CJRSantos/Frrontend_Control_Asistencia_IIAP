import 'dart:convert';
import 'package:control_asistencia/models/user_model.dart';
import 'package:control_asistencia/services/notification_service.dart';
import 'package:control_asistencia/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Gestor retires old work reminders and preserves event alerts',
      () async {
    final date = DateTime.now().add(const Duration(days: 1)).toIso8601String();
    SharedPreferences.setMockInitialValues({
      'notification_inbox_v1': jsonEncode([
        for (final id in [1001, 10011, 10045, 20001])
          {'id': id, 'date': date, 'scheduled': true, 'cancelled': false},
      ]),
    });
    final previous = StorageService.currentUser;
    addTearDown(() => StorageService.currentUserNotifier.value = previous);
    StorageService.currentUserNotifier.value = UserModel(
      id: 'gestor',
      email: 'gestor@example.com',
      fullName: 'Gestor',
      role: UserRole.GESTOR_EVENTO,
    );
    await NotificationService.scheduleAllAttendanceReminders();
    final entries = await NotificationService.getInbox();
    expect(entries.where((item) => item['cancelled'] == true), hasLength(3));
    expect(
        entries.singleWhere((item) => item['id'] == 20001)['cancelled'], false);
  });
}
