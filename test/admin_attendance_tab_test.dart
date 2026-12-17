import 'dart:convert';
import 'dart:io';
import 'package:control_asistencia/config/api_config.dart';
import 'package:control_asistencia/services/attendance_service.dart';
import 'package:control_asistencia/services/api_client.dart';
import 'package:control_asistencia/models/daily_roster.dart';
import 'package:control_asistencia/screens/tabs/admin_attendance_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
      'A missing daily route uses live users and marks, never a cached empty list',
      () async {
    SharedPreferences.setMockInitialValues({});
    final previous = HttpOverrides.current;
    HttpOverrides.global = null;
    final url = ApiConfig.baseUrl;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      await server.close(force: true);
      HttpOverrides.global = previous;
      await ApiConfig.setCustomBaseUrl(url);
    });
    var missing = 0;
    var denied = false;
    final day = DailyRoster.peruDate(DateTime.now());
    server.listen((request) async {
      final response = request.response..headers.contentType = ContentType.json;
      switch (request.uri.path) {
        case '/api/attendance/daily-roster':
          missing++;
          response.statusCode = 404;
          response.write(jsonEncode(
              {'message': 'Cannot GET /api/attendance/daily-roster'}));
        case '/api/users':
          response.write(jsonEncode([
            {'id': 's', 'role': 'SUPERVISOR'},
            {'id': 'e', 'role': 'EMPLOYEE'},
            {'id': 'p', 'role': 'EMPLOYEE'},
            {'id': 'a', 'role': 'ADMIN'},
            {'id': 'x', 'role': 'EMPLOYEE', 'is_active': false},
          ]));
        case '/api/attendance/all':
          if (denied) {
            response.statusCode = 403;
            response.write('{}');
            break;
          }
          response.write(jsonEncode([
            {
              'user_id': 's',
              'type': 'CHECK_IN',
              'timestamp': '${day}T20:00:00Z',
              'status': 'LATE'
            },
            {
              'user_id': 's',
              'type': 'CHECK_IN',
              'timestamp': '${day}T13:00:00Z',
              'status': 'ON_TIME',
              'work_date': day
            },
            {
              'user_id': 'e',
              'type': 'CHECK_IN',
              'timestamp': '${day}T15:00:00Z',
              'status': 'LATE'
            },
            {
              'user_id': 'p',
              'type': 'CHECK_OUT',
              'timestamp': '${day}T16:00:00Z',
              'status': 'RECORDED'
            },
            {
              'user_id': 'p',
              'type': 'CHECK_IN',
              'timestamp': '${day}T04:59:59Z',
              'status': 'LATE'
            },
          ]));
      }
      await response.close();
    });
    await ApiConfig.setCustomBaseUrl('http://127.0.0.1:${server.port}/api');
    final roster = await AttendanceService.getDailyRoster();
    expect(roster.entries.map((e) => e.status), DailyStatus.values);
    expect(roster.entries.first.hour, '08:00');
    denied = true;
    await expectLater(
        AttendanceService.getDailyRoster(),
        throwsA(
            isA<ApiException>().having((e) => e.statusCode, 'status', 403)));
    expect(missing, 1);
  });

  testWidgets('Daily totals count people, filter by role, search and refresh',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(384, 940);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({});
    final url = ApiConfig.baseUrl;
    final previous = HttpOverrides.current;
    HttpOverrides.global = null;
    final server = (await tester
        .runAsync(() => HttpServer.bind(InternetAddress.loopbackIPv4, 0)))!;
    addTearDown(() async {
      await server.close(force: true);
      HttpOverrides.global = previous;
      await ApiConfig.setCustomBaseUrl(url);
    });
    var requests = 0;
    await tester.runAsync(() async {
      server.listen((req) async {
        final res = req.response
          ..headers.contentType = ContentType.json
          ..headers.set(HttpHeaders.connectionHeader, 'close');
        if (req.uri.path != '/api/attendance/daily-roster') {
          res.statusCode = 404;
        } else {
          requests++;
          final marked = requests > 1;
          res.write(jsonEncode({
            'work_date': '2026-12-15',
            'people': [
              {
                'id': 'a',
                'full_name': 'Mateo Vargas',
                'role': 'SUPERVISOR',
                'office_location': 'Oficina Central',
                'check_in': '2026-12-15T13:48:00Z',
                'status': 'ON_TIME'
              },
              {
                'id': 'b',
                'full_name': 'Andrés Mendoza',
                'role': 'EMPLOYEE',
                'office_location': 'Sede Sur',
                'check_in': '2026-12-15T14:16:00Z',
                'status': 'LATE'
              },
              {
                'id': 'c',
                'full_name': 'Diego Castro',
                'role': 'EMPLOYEE',
                'office_location': 'Oficina Central',
                'check_in': marked ? '2026-12-15T14:19:00Z' : null,
                'status': marked ? 'LATE' : null
              },
            ]
          }));
        }
        await res.close();
      });
    });
    await ApiConfig.setCustomBaseUrl('http://127.0.0.1:${server.port}/api');
    Future<void> waitFor(String label) async {
      for (var n = 0; n < 60; n++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
        if (find.text(label).evaluate().isNotEmpty) return;
      }
      expect(find.text(label), findsOneWidget);
    }

    Widget screen(bool active) => MaterialApp(
        home: Scaffold(body: AdminAttendanceTab(active: active)));
    await tester.runAsync(() => tester.pumpWidget(screen(true)));
    await waitFor('3 mostrados');
    expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);
    expect(find.byTooltip('Volver'), findsNothing);
    expect(find.text('Asistencias'), findsNothing);
    expect(find.text('2  /  3'), findsOneWidget);
    expect(find.text('1'), findsNWidgets(3));
    expect(find.text('08:48'), findsOneWidget);
    expect(find.text('--:--'), findsOneWidget);
    await tester.tap(find.text('Supervisores'));
    await tester.pumpAndSettle();
    expect(find.text('1  /  1'), findsOneWidget);
    expect(find.text('1 mostrado'), findsOneWidget);
    await tester.tap(find.text('Usuarios'));
    await tester.pumpAndSettle();
    expect(find.text('1  /  2'), findsOneWidget);
    await tester.tap(find.text('Pendiente').first);
    await tester.pumpAndSettle();
    expect(find.text('Diego Castro'), findsOneWidget);
    expect(find.text('Andrés Mendoza'), findsNothing);
    await tester.tap(find.text('Todos').last);
    await tester.pumpAndSettle();
    for (final query in ['andres', 'sur']) {
      await tester.enterText(find.byType(TextField), query);
      await tester.pump();
      expect(find.text('Andrés Mendoza'), findsOneWidget);
      expect(find.text('Diego Castro'), findsNothing);
      expect(find.text('1  /  2'), findsOneWidget);
    }
    await tester.tap(find.byTooltip('Limpiar búsqueda'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(screen(false));
    await tester.pump(const Duration(seconds: 35));
    expect(requests, 1);
    await tester.runAsync(() => tester.pumpWidget(screen(true)));
    await waitFor('2  /  2');
    expect(find.text('09:19'), findsOneWidget);
    expect(find.byTooltip('Volver'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
