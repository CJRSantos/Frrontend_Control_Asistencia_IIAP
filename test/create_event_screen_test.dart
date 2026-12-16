import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:control_asistencia/config/api_config.dart';
import 'package:control_asistencia/models/event_model.dart';
import 'package:control_asistencia/models/user_model.dart';
import 'package:control_asistencia/screens/events/create_event_screen.dart';
import 'package:control_asistencia/services/connectivity_service.dart';
import 'package:control_asistencia/services/event_service.dart';
import 'package:control_asistencia/services/storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Creates a real event with modality, schedule, shifts and QR toggle',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 960);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    SharedPreferences.setMockInitialValues({});
    final previousUrl = ApiConfig.baseUrl;
    final previousUser = StorageService.currentUser;
    final previousOnline = ConnectivityService.isOnline;
    final previousEvents = EventService.eventsNotifier.value;
    final previousOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() async {
      HttpOverrides.global = previousOverrides;
      StorageService.currentUserNotifier.value = previousUser;
      ConnectivityService.isOnlineNotifier.value = previousOnline;
      EventService.eventsNotifier.value = previousEvents;
      await ApiConfig.setCustomBaseUrl(previousUrl);
    });

    StorageService.currentUserNotifier.value = UserModel(
      id: 'admin-1',
      email: 'eventos@iiap.gob.pe',
      fullName: 'Admin de Eventos',
      role: UserRole.ADMIN_EVENTO,
    );
    ConnectivityService.isOnlineNotifier.value = true;

    Map<String, dynamic>? sentPayload;
    late Completer<void> requestStarted;
    late Completer<void> releaseResponse;
    final server = await tester.runAsync(
      () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    expect(server, isNotNull);
    addTearDown(() async => server!.close(force: true));

    await tester.runAsync(() async {
      requestStarted = Completer<void>();
      releaseResponse = Completer<void>();
      server!.listen((request) async {
        final response = request.response
          ..headers.contentType = ContentType.json
          ..headers.set(HttpHeaders.connectionHeader, 'close');
        if (request.method == 'GET' && request.uri.path == '/api/events') {
          requestStarted.complete();
          await releaseResponse.future;
          response.write('[]');
        } else if (request.method == 'POST' && request.uri.path == '/api/events') {
          sentPayload = jsonDecode(
            await utf8.decoder.bind(request).join(),
          ) as Map<String, dynamic>;
          response.statusCode = 201;
          response.write(jsonEncode({
            'id': 'evt-created-1',
            ...sentPayload!,
            'created_by_id': 'admin-1',
            'created_by_role': 'ADMIN_EVENTO',
            'created_at': DateTime.now().toUtc().toIso8601String(),
            'status': 'UPCOMING',
            'attendees_count': 0,
            'attendees': [],
          }));
        } else {
          response.statusCode = 404;
          response.write('{}');
        }
        await response.close();
      });
    });

    await ApiConfig.setCustomBaseUrl('http://127.0.0.1:${server!.port}/api');

    EventModel? returned;
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    returned = await Navigator.of(context).push<EventModel>(
                      MaterialPageRoute(
                        builder: (_) => const CreateEventScreen(),
                      ),
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
    });

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Crear nuevo evento'), findsOneWidget);
    expect(find.text('Portada del evento'), findsOneWidget);
    expect(find.text('Información general'), findsOneWidget);
    expect(find.text('Fecha y ubicación'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Ej. Workshop de Liderazgo Ágil'),
      'Workshop de Liderazgo Ágil',
    );
    await tester.enterText(
      find.widgetWithText(
        TextFormField,
        'Describe brevemente la sesión o agenda del evento.',
      ),
      'Sesión práctica sobre coordinación de equipos.',
    );

    await tester.tap(find.text('Híbrido'));
    await tester.pump();

    final locationField = find.widgetWithText(
      TextFormField,
      'Ej. Sala Innovación - Piso 3 o enlace',
    );
    await tester.ensureVisible(locationField);
    await tester.enterText(locationField, 'Sala Innovación - Piso 3 y Zoom');

    await tester.scrollUntilVisible(
      find.text('Turnos'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Turnos'), findsOneWidget);
    expect(
      find.text('Selecciona los turnos habilitados para asistir'),
      findsOneWidget,
    );
    expect(find.text('Agregar'), findsNothing);
    expect(find.text('09:00 - 13:00'), findsNothing);
    expect(find.text('14:00 - 18:00'), findsNothing);
    expect(find.text('19:00 - 22:00'), findsNothing);
    expect(find.byIcon(Icons.edit_outlined), findsNothing);

    await tester.ensureVisible(find.text('Turno Tarde'));
    await tester.tap(find.text('Turno Tarde'));
    await tester.pump();

    await tester.scrollUntilVisible(
      find.text('Publicar evento'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Generar QR al publicar'), findsOneWidget);
    expect(find.text('Publicar evento'), findsOneWidget);

    final submitBtn = find.text('Publicar evento');
    await tester.ensureVisible(submitBtn);
    // La consulta anterior a la publicación aún no incluye el evento nuevo.
    late Future<List<EventModel>> pendingRefresh;
    await tester.runAsync(() async {
      pendingRefresh = EventService.getEvents(forceRefresh: true);
      await requestStarted.future.timeout(const Duration(seconds: 5));
    });
    await tester.runAsync(() => tester.tap(submitBtn));

    for (var attempt = 0; attempt < 50 && returned == null; attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(sentPayload, isNotNull);
    expect(sentPayload!['title'], 'Workshop de Liderazgo Ágil');
    expect(sentPayload!['modality'], 'hibrido');
    expect(sentPayload!['location'], 'Sala Innovación - Piso 3 y Zoom');
    expect(sentPayload!['requires_attendance'], isTrue);
    final shifts = sentPayload!['shifts'] as List;
    expect(shifts.length, 3);
    expect(shifts[0]['enabled'], isTrue);
    expect(shifts[1]['enabled'], isTrue);
    expect(shifts[2]['enabled'], isFalse);

    expect(returned, isNotNull);
    await tester.runAsync(() async {
      releaseResponse.complete();
      final refreshed = await pendingRefresh;
      expect(refreshed.map((e) => e.id), contains(returned!.id));
    });
    expect(
      EventService.eventsNotifier.value.map((e) => e.id),
      contains(returned!.id),
    );
    expect(returned!.id, 'evt-created-1');
    expect(returned!.modality, EventModality.hibrido);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
