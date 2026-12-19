import 'package:control_asistencia/models/event_model.dart';
import 'package:control_asistencia/models/user_model.dart';
import 'package:control_asistencia/screens/events/event_certificate_modal.dart';
import 'package:control_asistencia/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('StorageService migrates legacy token out of SharedPreferences and never persists plaintext password', () async {
    SharedPreferences.setMockInitialValues({
      'auth_token': 'legacy-jwt-token',
      'auth_saved_password': 'legacy-secret-password',
    });

    await StorageService.init();
    var prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('auth_saved_password'), isFalse);
    expect(prefs.containsKey('auth_token'), isFalse);
    expect(await StorageService.getToken(), 'legacy-jwt-token');

    final user = UserModel(
      id: 'u-sec-1',
      email: 'seguridad@iiap.gob.pe',
      fullName: 'Usuario Prueba',
      role: UserRole.USER,
    );
    await StorageService.saveSession(
      token: 'jwt-token-123',
      user: user,
      email: user.email,
      password: 'MiPasswordSeguro!123',
    );

    prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('auth_saved_password'), isFalse);
    expect(prefs.containsKey('auth_token'), isFalse);
    expect(await StorageService.getToken(), 'jwt-token-123');
    expect(await StorageService.getSavedCredentials(), isNull);
  });

  test('EventCertificateModal.verificationCode is deterministic SHA-256 and web-safe', () {
    final event = EventModel(
      id: 'evt-123',
      title: 'Evento Seguridad',
      description: 'Desc',
      location: 'Iquitos',
      startDate: DateTime.utc(2026, 12, 19, 10),
      endDate: DateTime.utc(2026, 12, 19, 12),
      type: EventType.INSTITUCIONAL,
      requiresAttendance: true,
      qrCode: 'IIAP-EVT-123',
      createdById: 'admin-1',
      createdByName: 'Admin',
      createdByRole: 'ADMIN',
      createdAt: DateTime.utc(2026, 12, 19, 9),
      status: EventStatus.UPCOMING,
    );
    final attendee = EventAttendeeModel(
      id: 'att-1',
      userId: 'user-1',
      userName: 'Camila Herrera',
      userEmail: 'camila@iiap.gob.pe',
      documentNumber: '12345678',
      registeredAt: DateTime.utc(2026, 12, 19, 10, 5),
    );

    final code1 = EventCertificateModal.verificationCode(event, attendee);
    final code2 = EventCertificateModal.verificationCode(event, attendee);
    expect(code1, code2);
    expect(code1, matches(RegExp(r'^IIAP-CERT-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}$')));
    final eventWithAttendee = event.copyWith(attendees: [attendee]);
    expect(EventCertificateModal.matchRegistration(eventWithAttendee, code1), isNotNull);

    // Verificar compatibilidad retroactiva con constancias previas (FNV-1a 64-bit)
    final legacyHex = () {
      var hash = BigInt.parse('cbf29ce484222325', radix: 16);
      final prime = BigInt.parse('100000001b3', radix: 16);
      final mask = BigInt.parse('ffffffffffffffff', radix: 16);
      for (final b in 'evt-123_user-1_${attendee.registeredAt.millisecondsSinceEpoch}'.codeUnits) {
        hash = (hash ^ BigInt.from(b)) & mask;
        hash = (hash * prime) & mask;
      }
      final h = hash.toRadixString(16).toUpperCase().padLeft(16, '0');
      return 'IIAP-CERT-${h.substring(0, 4)}-${h.substring(4, 8)}-${h.substring(8, 12)}';
    }();
    expect(EventCertificateModal.matchRegistration(eventWithAttendee, legacyHex), isNotNull);
  });
}
