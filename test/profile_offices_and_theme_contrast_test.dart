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

  testWidgets('Profile offers only central offices and persists the code and modality', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 740);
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

    await tester.ensureVisible(find.text('Área / Oficina').first);
    await tester.tap(find.text('Área / Oficina').first);
    await tester.pumpAndSettle();
    expect(find.text('Seleccionar oficina'), findsOneWidget);
    expect(find.text('Área y modalidad de trabajo'), findsOneWidget);
    expect(find.text('Área / Oficina'), findsNWidgets(2));
    final field = find.byType(DropdownButtonFormField<String>);
    final dropdown = tester.widget<DropdownButton<String>>(
        find.descendant(of: field, matching: find.byType(DropdownButton<String>)));
    expect(dropdown.value, isNull);
    expect(dropdown.items!.map((item) => item.value), [
      'GESCON', 'OGA / OA', 'OPP', 'OAJ', 'OCI', 'OCT', 'OGTI / TI',
      'DBIO', 'BOSQUES', 'SOCIODIVERSIDAD', 'PE / GG',
    ]);
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.text('GESCON – Gestión de la Información Científica').last);
    await tester.pumpAndSettle();
    expect(tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Guardar')).onPressed, isNull);

    // Elegir modalidad Remoto y guardar
    await tester.tap(find.text('Remoto'));
    await tester.pump();
    await tester.runAsync(() => tester.tap(find.text('Guardar')));
    for (var i = 0; i < 80 && find.byType(Dialog).evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(Dialog), findsNothing);
    await tester.pumpAndSettle();

    expect(savedPatchBody, isNotNull);
    expect(
      savedPatchBody!['office_location'],
      'GESCON',
    );
    expect(savedPatchBody!['work_modality'], 'Remoto');
    expect(
      StorageService.currentUser?.officeLocation,
      'GESCON',
    );
    expect(StorageService.currentUser?.workModality, 'Remoto');
    expect(
      find.text('GESCON · Remoto'),
      findsOneWidget,
    );
    await tester.tap(find.text('Área / Oficina').first);
    await tester.pumpAndSettle();
    expect(tester.widget<DropdownButton<String>>(find.descendant(
        of: field, matching: find.byType(DropdownButton<String>))).value, 'GESCON');
    expect(tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Guardar')).onPressed, isNotNull);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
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
    for (var i = 0; i < 80 && find.byType(Dialog).evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(Dialog), findsNothing);
    await tester.pumpAndSettle();

    expect(savedPatchBody, isNotNull);
    expect(savedPatchBody!['position'], 'Soporte TI');
    expect(StorageService.currentUser?.position, 'Soporte TI');
    expect(find.text('Soporte TI'), findsNWidgets(2));

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
