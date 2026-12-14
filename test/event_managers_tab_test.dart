import 'dart:convert';
import 'dart:io';

import 'package:control_asistencia/config/api_config.dart';
import 'package:control_asistencia/models/user_model.dart';
import 'package:control_asistencia/screens/tabs/event_managers_tab.dart';
import 'package:control_asistencia/services/storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Lists eligible users and confirms promotion through the API',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(374, 886);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({});
    final previousUrl = ApiConfig.baseUrl;
    final previousUser = StorageService.currentUser;
    final previousOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() async {
      HttpOverrides.global = previousOverrides;
      StorageService.currentUserNotifier.value = previousUser;
      await ApiConfig.setCustomBaseUrl(previousUrl);
    });
    StorageService.currentUserNotifier.value = UserModel(
      id: 'operator',
      email: 'admin@example.com',
      fullName: 'Admin de prueba',
      role: UserRole.ADMIN_EVENTO,
    );

    final server = await tester.runAsync(
      () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    expect(server, isNotNull);
    final received = <String>[];
    var promoted = false;
    await tester.runAsync(() async {
      server!.listen((request) async {
        final response = request.response
          ..headers.contentType = ContentType.json
          ..headers.set(HttpHeaders.connectionHeader, 'close');
        if (request.method == 'GET' && request.uri.path == '/api/users') {
          response.write(jsonEncode([
            {
              'id': 'employee',
              'full_name': 'Mateo Vargas',
              'role': promoted ? 'GESTOR_EVENTO' : 'EMPLOYEE',
              'position': 'Analista UX'
            },
            {
              'id': 'manager',
              'full_name': 'Camila Herrera',
              'role': 'GESTOR_EVENTO'
            },
            if (promoted)
              {
                'id': 'other-manager',
                'full_name': 'Lucía Paredes',
                'role': 'GESTOR_EVENTO'
              },
            {
              'id': 'protected',
              'full_name': 'Supervisión',
              'role': 'SUPERVISOR'
            },
            {
              'id': 'inactive',
              'full_name': 'Usuario inactivo',
              'role': 'EMPLOYEE',
              'is_active': false
            },
          ]));
        } else if (request.method == 'PATCH' &&
            request.uri.path == '/api/users/employee/role') {
          final body = await utf8.decoder.bind(request).join();
          received.add(body);
          final parsed = jsonDecode(body) as Map<String, dynamic>;
          if (received.length == 1) {
            response.statusCode = 403;
            response.write(jsonEncode({'message': 'Acceso denegado.'}));
          } else {
            final nextRole = parsed['role']?.toString() ?? 'GESTOR_EVENTO';
            promoted = nextRole == 'GESTOR_EVENTO';
            response.write(jsonEncode({
              'user': {
                'id': 'employee',
                'full_name': 'Mateo Vargas',
                'role': nextRole,
              },
            }));
          }
        } else {
          response.statusCode = 404;
          response.write('{}');
        }
        await response.close();
      });
    });
    addTearDown(() async => server!.close(force: true));
    await ApiConfig.setCustomBaseUrl('http://127.0.0.1:${server!.port}/api');

    Future<void> waitFor(Finder finder) async {
      for (var attempt = 0; attempt < 50; attempt++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
        if (finder.evaluate().isNotEmpty) return;
      }
      expect(finder, findsOneWidget);
    }

    await tester.runAsync(() => tester.pumpWidget(
          MaterialApp(home: EventManagersTab(onBack: () {})),
        ));
    await waitFor(find.text('Mateo Vargas'));
    expect(find.text('1 gestor'), findsOneWidget);
    expect(find.text('Todos (2)'), findsOneWidget);
    expect(find.text('Gestores (1)'), findsOneWidget);
    expect(find.text('Sin asignar (1)'), findsOneWidget);
    expect(find.text('Supervisión'), findsNothing);
    expect(find.text('Usuario inactivo'), findsNothing);

    await tester.enterText(find.byType(TextField), 'analista');
    await tester.pump();
    expect(find.text('Camila Herrera'), findsNothing);
    await tester.tap(find.text('Mateo Vargas'));
    await tester.pumpAndSettle();
    await tester.runAsync(
        () => tester.tap(find.text('Asignar como gestor de eventos')));
    await waitFor(find.text('Acceso denegado.'));
    await waitFor(find.text('1 gestor'));
    await tester.runAsync(
        () => tester.tap(find.text('Asignar como gestor de eventos')));
    await waitFor(find.text('3 gestores'));
    expect(find.text('Todos (3)'), findsOneWidget);
    expect(find.text('Gestores (3)'), findsOneWidget);
    expect(find.text('Sin asignar (0)'), findsOneWidget);
    expect(
        find.text('Mateo Vargas ahora es gestor de eventos.'), findsOneWidget);

    await tester.tap(find.text('Quitar').first);
    await tester.pumpAndSettle();
    expect(find.text('Quitar gestor de eventos'), findsOneWidget);
    await tester.runAsync(() => tester.tap(find.text('Sí, quitar')));
    await waitFor(find.text('1 gestor'));
    expect(find.text('Todos (2)'), findsOneWidget);
    expect(find.text('Gestores (1)'), findsOneWidget);
    expect(find.text('Sin asignar (1)'), findsOneWidget);
    expect(find.text('Mateo Vargas volvió a ser colaborador.'), findsOneWidget);
    expect(received.map(jsonDecode), [
      {'role': 'GESTOR_EVENTO'},
      {'role': 'GESTOR_EVENTO'},
      {'role': 'EMPLOYEE'},
    ]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
