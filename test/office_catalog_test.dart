import 'dart:convert';

import 'package:control_asistencia/models/daily_roster.dart';
import 'package:control_asistencia/models/event_model.dart';
import 'package:control_asistencia/models/office_catalog.dart';
import 'package:control_asistencia/models/user_model.dart';
import 'package:control_asistencia/services/storage_service.dart';
import 'package:control_asistencia/services/users_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Internal area and external institution stay separate', () {
    final staff = EventAttendeeModel.fromJson({
      'user_department': 'OA',
      'shift': 'Seleccionar',
      'gender': 'Seleccionar',
    });
    expect(staff.userDepartment, 'OGA / OA');
    expect(staff.shift, isNull);
    expect(staff.gender, isNull);
    final guest = EventAttendeeModel.fromJson({
      'is_external': true,
      'user_department': 'Universidad invitada',
    });
    expect(guest.institution, 'Universidad invitada');
  });

  test('Central office codes, names and historical aliases are interchangeable',
      () {
    for (final entry in centralOffices.entries) {
      expect(officeCode(entry.value), entry.key);
      expect(officeCode('${entry.key} – ${entry.value}'), entry.key);
      for (final alias in entry.key.split(' / ')) {
        expect(officeCode(alias.toLowerCase()), entry.key);
      }
    }
    expect(officeCode('OGTI - Oficina de Tecnologías de la Información'),
        'OGTI / TI');
    expect(officeCode('Unidad regional desconocida'), isNull);
    expect(officeCode(17), isNull);
    expect(modalityName('HIBRIDO'), 'Híbrido');
  });

  test('Invalid selectors stay empty through copies, storage and attendance',
      () {
    final entry = DailyEntry.fromJson({
      'position': 'Coordinador',
      'office_location': 'Seleccionar',
      'work_modality': 'Remoto',
      'role': 'Seleccionar',
      'gender': 'Seleccionar',
    });
    expect(entry.site, 'Sin área asignada');
    final user = entry.person.copyWith(workModality: ' SELECCIONAR ');
    expect(user.assignedRole, isNull);
    expect(user.role, UserRole.USER);
    expect(user.officeLocation, isNull);
    expect(user.workModality, isNull);
    expect(user.gender, isNull);
    expect(jsonEncode(user.toJson()).toLowerCase(),
        isNot(contains('seleccionar')));
  });

  test('Invalid values cannot be sent by the profile service', () async {
    for (final key in [
      'office_location',
      'work_modality',
      'gender',
      'position'
    ]) {
      await expectLater(UsersService.updateProfile({key: ' Seleccionar '}),
          throwsArgumentError);
    }
  });

  test('Restore previous local aliases into the shared session', () async {
    SharedPreferences.setMockInitialValues({
      'auth_user_data': jsonEncode({'id': 'legacy', 'role': 'USER'}),
      'office_location_legacy': 'ti',
      'office_modality_legacy': 'hibrido',
    });
    await StorageService.init();
    expect(StorageService.currentUser!.officeSummary, 'OGTI / TI · Híbrido');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('office_location_legacy'), 'OGTI / TI');
    await StorageService.clearSession();
  });
}
