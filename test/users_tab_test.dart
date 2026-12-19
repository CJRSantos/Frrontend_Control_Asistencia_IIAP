import 'dart:convert';
import 'dart:io';

import 'package:control_asistencia/config/api_config.dart';
import 'package:control_asistencia/models/user_model.dart';
import 'package:control_asistencia/widgets/dashboard_user_header.dart';
import 'package:control_asistencia/screens/tabs/users_tab.dart';
import 'package:control_asistencia/services/storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Admin searches and changes roles without account creation',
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
      role: UserRole.ADMIN,
    );

    final server = await tester.runAsync(
      () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    expect(server, isNotNull);

    final calls = <String>[];
    await tester.runAsync(() async {
      server!.listen((request) async {
        final response = request.response
          ..headers.contentType = ContentType.json
          ..headers.set(HttpHeaders.connectionHeader, 'close');
        calls.add('${request.method} ${request.uri.path}');
        final raw = await utf8.decoder.bind(request).join();
        if (request.method == 'GET') {
          response.write(jsonEncode([
            {'id': 'operator', 'full_name': 'Admin de prueba', 'role': 'ADMIN'},
            {
              'id': 'employee',
              'full_name': 'Lucía Paredes',
              'role': 'EMPLOYEE',
              'office_location': 'OGTI / TI',
              'email': 'lp@example.com'
            },
          ]));
        } else if (request.method == 'PATCH') {
          final body = jsonDecode(raw);
          if (body['role'] == 'ADMIN') {
            response.statusCode = 403;
            response.write(jsonEncode({'message': 'Cambio rechazado.'}));
            await response.close();
            return;
          }
          response.write(jsonEncode({
            'user': {'id': 'employee', 'role': body['role']}
          }));
        } else {
          response.statusCode = 405;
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

    await tester.runAsync(() =>
        tester.pumpWidget(const MaterialApp(home: Scaffold(body: UsersTab()))));
    await waitFor(find.text('Lucía Paredes'));
    expect(find.widgetWithText(DashboardUserHeader, 'Admin de prueba'),
        findsOneWidget);
    expect(find.text('Usuarios'), findsNothing);
    expect(find.text('Todos (2)'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Colaborador'));
    await tester.pumpAndSettle();
    expect(find.text('Admin de prueba'), findsOneWidget);
    await tester.tap(find.text('Todos (2)'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<DropdownButton<UserRole>>(
                find.byType(DropdownButton<UserRole>).first)
            .onChanged,
        isNull);
    for (final q in ['ogti', 'tecnologias', 'lucia', 'lp@']) {
      await tester.enterText(find.byType(TextField), q);
      await tester.pump();
      expect(find.text('Lucía Paredes'), findsOneWidget);
      expect(find.text('Admin de prueba'), findsOneWidget);
    }
    await tester.tap(find.byType(DropdownButton<UserRole>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Admin General').last);
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(find.text('Cambiar rol')));
    await waitFor(find.text('Cambio rechazado.'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<DropdownButton<UserRole>>(
                find.byType(DropdownButton<UserRole>))
            .value,
        UserRole.USER);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<UserRole>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Supervisor').last);
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(find.text('Cambiar rol')));
    await waitFor(find.text('Rol actualizado para Lucía Paredes.'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<DropdownButton<UserRole>>(
                find.byType(DropdownButton<UserRole>))
            .value,
        UserRole.SUPERVISOR);
    expect(find.text('Nuevo'), findsNothing);
    expect(StorageService.currentUser?.id, 'operator');
    expect(calls, [
      'GET /api/users',
      'PATCH /api/users/employee/role',
      'PATCH /api/users/employee/role',
    ]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
