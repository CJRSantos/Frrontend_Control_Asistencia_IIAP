import 'dart:convert';
import 'dart:io';

import 'package:control_asistencia/config/api_config.dart';
import 'package:control_asistencia/models/user_model.dart';
import 'package:control_asistencia/screens/tabs/profile_tab.dart';
import 'package:control_asistencia/services/storage_service.dart';
import 'package:control_asistencia/services/theme_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = la > lb ? la : lb;
  final darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  test('All AppAccentColor themes achieve >= 4.5:1 WCAG AA contrast on primary buttons', () {
    for (final accent in AppAccentColor.values) {
      for (final isDark in const [false, true]) {
        final bg = accent.primaryOf(isDark);
        final fg = ThemeService.onColor(bg);
        final ratio = _contrastRatio(bg, fg);
        expect(
          ratio,
          greaterThanOrEqualTo(4.5),
          reason:
              'Tema ${accent.displayName} (${isDark ? "dark" : "light"}) tiene contraste insuficiente: ${ratio.toStringAsFixed(2)}:1',
        );
      }
    }
  });

  test('ThemeService persists and restores user theme preferences cleanly', () async {
    SharedPreferences.setMockInitialValues({});
    await ThemeService.init();
    await ThemeService.applyFromUser(appTheme: 'yellow', appThemeMode: 'dark');
    expect(ThemeService.currentAccent, AppAccentColor.cyberGold);
    expect(ThemeService.themeModeNotifier.value, ThemeMode.dark);

    // Simular reinicio de la app recargando desde SharedPreferences
    ThemeService.accentColorNotifier.value = AppAccentColor.verdeSelva;
    ThemeService.themeModeNotifier.value = ThemeMode.light;
    await ThemeService.init();
    expect(ThemeService.currentAccent, AppAccentColor.cyberGold);
    expect(ThemeService.themeModeNotifier.value, ThemeMode.dark);
  });

  testWidgets('Profile office modal loads real offices from API, handles error/empty, and persists to backend', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 960);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    SharedPreferences.setMockInitialValues({});
    await ThemeService.init();
    final previousUrl = ApiConfig.baseUrl;
    final previousUser = StorageService.currentUser;
    final previousOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() async {
      HttpOverrides.global = previousOverrides;
      StorageService.currentUserNotifier.value = previousUser;
      await ApiConfig.setCustomBaseUrl(previousUrl);
    });

    final user = UserModel(
      id: 'user-office-1',
      email: 'dev@iiap.gob.pe',
      fullName: 'Colaborador IIAP',
      role: UserRole.ADMIN_EVENTO,
    );
    await StorageService.saveSession(token: 'test-token', user: user);

    int officesCallCount = 0;
    Map<String, dynamic>? savedPatchBody;

    final server = await tester.runAsync(
      () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    expect(server, isNotNull);
    addTearDown(() async => server!.close(force: true));

    await tester.runAsync(() async {
      server!.listen((request) async {
        final response = request.response
          ..headers.contentType = ContentType.json
          ..headers.set(HttpHeaders.connectionHeader, 'close');

        if (request.method == 'GET' && request.uri.path == '/api/auth/me') {
          response.statusCode = 200;
          response.write(jsonEncode(user.toJson()));
        } else if (request.method == 'GET' && request.uri.path == '/api/users/offices') {
          officesCallCount++;
          if (officesCallCount == 1) {
            response.statusCode = 500;
            response.write(jsonEncode({'message': 'Error de prueba'}));
          } else {
            response.statusCode = 200;
            response.write(jsonEncode([
              {
                'id': 'off-1',
                'code': 'IIAP-IQUITOS-CENTRAL',
                'name': 'Sede Central IIAP - Iquitos',
                'city': 'Iquitos',
              },
              {
                'id': 'off-2',
                'code': 'IIAP-IQUITOS-OGTI',
                'name': 'OGTI - Oficina de Tecnologías de la Información',
                'city': 'Iquitos',
              },
            ]));
          }
        } else if (request.method == 'PATCH' && request.uri.path == '/api/users/me') {
          savedPatchBody = jsonDecode(
            await utf8.decoder.bind(request).join(),
          ) as Map<String, dynamic>;
          response.statusCode = 200;
          response.write(jsonEncode({
            ...user.toJson(),
            ...savedPatchBody!,
          }));
        } else {
          response.statusCode = 404;
          response.write('{}');
        }
        await response.close();
      });
    });

    await ApiConfig.setCustomBaseUrl('http://127.0.0.1:${server!.port}/api');

    await tester.runAsync(() async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ProfileTab())),
      );
    });
    await tester.pumpAndSettle();

    // No deben existir oficinas de ejemplo hardcodeadas
    expect(find.textContaining('Oficina Central - Piso 4'), findsNothing);
    expect(find.text('Seleccionar oficina'), findsOneWidget);

    // Abrir modal -> primer intento falla (500) -> aparece estado de error y Reintentar
    await tester.tap(find.text('Oficina'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 20 && find.text('Reintentar').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump();
    }
    expect(find.text('Reintentar'), findsOneWidget);

    // Reintentar -> carga oficinas reales desde API
    await tester.tap(find.text('Reintentar'));
    await tester.pump();
    for (var i = 0; i < 30 && find.text('Selecciona una oficina').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump();
    }
    expect(find.text('Selecciona una oficina'), findsOneWidget);

    // Abrir desplegable y elegir oficina real
    await tester.tap(find.text('Selecciona una oficina'));
    await tester.pumpAndSettle();
    expect(find.text('Sede Central IIAP - Iquitos'), findsWidgets);
    expect(find.text('Oficina Central - Piso 4'), findsNothing);
    await tester.tap(find.text('OGTI - Oficina de Tecnologías de la Información').last);
    await tester.pumpAndSettle();

    // Elegir modalidad Remoto y guardar
    await tester.tap(find.text('Remoto'));
    await tester.pump();
    await tester.runAsync(() => tester.tap(find.text('Guardar')));
    for (var i = 0; i < 40 && savedPatchBody == null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(savedPatchBody, isNotNull);
    expect(
      savedPatchBody!['office_location'],
      'OGTI - Oficina de Tecnologías de la Información',
    );
    expect(savedPatchBody!['work_modality'], 'Remoto');
    expect(
      StorageService.currentUser?.officeLocation,
      'OGTI - Oficina de Tecnologías de la Información',
    );
    expect(StorageService.currentUser?.workModality, 'Remoto');
    expect(
      find.text('OGTI - Oficina de Tecnologías de la Información · Remoto'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'Profile office role selector adds Gestion y Administracion, normalizes legacy Admin role, and persists selection',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    await ThemeService.init();

    final adminUser = UserModel(
      id: 'admin-1',
      email: 'admin@iiap.gob.pe',
      fullName: 'Juan Martinez',
      role: UserRole.ADMIN,
      position: 'Ingeniero de Sistemas / Administrador General',
    );
    await StorageService.saveSession(token: 'jwt-test', user: adminUser);

    Map<String, dynamic>? savedPatchBody;
    HttpServer? server;
    await tester.runAsync(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server!.listen((HttpRequest request) async {
        final response = request.response;
        response.headers.contentType = ContentType.json;
        if (request.method == 'PATCH' && request.uri.path == '/api/users/me') {
          savedPatchBody = jsonDecode(
            await utf8.decoder.bind(request).join(),
          ) as Map<String, dynamic>;
          response.statusCode = 200;
          response.write(jsonEncode({
            ...adminUser.toJson(),
            ...savedPatchBody!,
          }));
        } else {
          response.statusCode = 200;
          response.write('[]');
        }
        await response.close();
      });
    });
    addTearDown(() async {
      await server?.close(force: true);
    });
    await ApiConfig.setCustomBaseUrl('http://127.0.0.1:${server!.port}/api');

    await tester.runAsync(() async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ProfileTab())));
    });
    await tester.pumpAndSettle();

    expect(find.text('Administrador General'), findsOneWidget);

    await tester.ensureVisible(find.text('Rol en la oficina'));
    await tester.tap(find.text('Rol en la oficina'));
    await tester.pumpAndSettle();

    expect(find.text('Rol en la oficina'), findsWidgets);
    await tester.tap(find.text('Administrador General').last);
    await tester.pumpAndSettle();

    expect(find.text('Selecciona tu rol'), findsOneWidget);
    expect(find.text('Desarrollo'), findsOneWidget);
    expect(find.text('Diseño'), findsOneWidget);
    expect(find.text('Híbridos (Desarrollo + Diseño)'), findsOneWidget);

    final gestionFinder = find.text('Gestión y Administración');
    await tester.scrollUntilVisible(gestionFinder, 200, scrollable: find.byType(Scrollable).last);
    expect(gestionFinder, findsOneWidget);

    final adminTile = find.ancestor(
      of: find.text('Administrador General').last,
      matching: find.byType(ListTile),
    );
    expect(
      find.descendant(of: adminTile, matching: find.byIcon(Icons.radio_button_checked)),
      findsOneWidget,
    );

    final soporteFinder = find.text('Soporte TI');
    await tester.scrollUntilVisible(soporteFinder, 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(soporteFinder);
    await tester.pumpAndSettle();

    await tester.runAsync(() => tester.tap(find.text('Guardar')));
    for (var i = 0; i < 40 && savedPatchBody == null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(savedPatchBody, isNotNull);
    expect(savedPatchBody!['position'], 'Soporte TI');
    expect(StorageService.currentUser?.position, 'Soporte TI');
    expect(find.text('Soporte TI'), findsNWidgets(2));

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
