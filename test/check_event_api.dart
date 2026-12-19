// Ejecutar con flutter test test/check_event_api.dart para consultar la API configurada.
import 'dart:io';
import 'package:control_asistencia/config/api_config.dart';
import 'package:control_asistencia/services/event_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Consulta de solo lectura de la agenda de eventos', () async {
    final previous = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = previous);
    // Almacenamiento aislado sin sesión ni operaciones pendientes de envío.
    SharedPreferences.setMockInitialValues({});
    await ApiConfig.init();
    final events = await EventService.getEvents(forceRefresh: true);
    expect(EventService.eventsServerConfirmedNotifier.value, isTrue);
    expect(
        events.every((event) => event.id.isNotEmpty && !event.pendingCreation),
        isTrue);
    final now = DateTime.now();
    final assigned = events.where((e) => e.managerIds.isNotEmpty).length;
    final active = events
        .where((e) => e.endDate.isAfter(now) && !e.startDate.isAfter(now))
        .length;
    // ignore: avoid_print
    print(
        'Eventos recibidos: ${events.length}. Con gestores: $assigned. En horario: $active.');
  });
}
