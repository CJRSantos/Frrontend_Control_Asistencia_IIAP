import 'package:control_asistencia/models/user_model.dart';
import 'package:control_asistencia/widgets/dashboard_user_header.dart';
import 'package:control_asistencia/screens/home_screen.dart';
import 'package:control_asistencia/screens/tabs/admin_attendance_tab.dart';
import 'package:control_asistencia/screens/events/event_qr_generator_screen.dart';
import 'package:control_asistencia/screens/qr/qr_display_screen.dart';
import 'package:control_asistencia/services/storage_service.dart';
import 'package:control_asistencia/services/theme_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> pumpHomeForRole(WidgetTester tester, UserRole role) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = role == UserRole.GESTOR_EVENTO
        ? const Size(292, 712)
        : const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    SharedPreferences.setMockInitialValues({});
    await ThemeService.init();
    HomeScreen.currentTabNotifier.value = 0;

    final user = UserModel(
      id: 'role-test-${role.name}',
      email: '${role.name.toLowerCase()}@iiap.gob.pe',
      fullName: 'Usuario ${role.displayName}',
      role: role,
      officeLocation: 'SOCIODIVERSIDAD',
    );
    await StorageService.saveSession(token: 'mock-token', user: user);
    addTearDown(() async {
      HomeScreen.currentTabNotifier.value = 0;
      await StorageService.clearSession();
    });

    await tester.pumpWidget(
      const MaterialApp(home: HomeScreen()),
    );
    await tester.pump();
  }

  for (final role in UserRole.values) {
    testWidgets('${role.name} reflects office changes in home and events', (tester) async {
      await pumpHomeForRole(tester, role);
      expect(find.textContaining('SOCIODIVERSIDAD'), findsWidgets);
      final user = StorageService.currentUser!;
      await StorageService.updateCurrentUser(user.copyWith(officeLocation: 'OA'));
      await tester.pump();
      expect(find.textContaining('OGA / OA'), findsWidgets);
      await tester.tap(find.widgetWithText(NavigationDestination, 'Eventos'));
      await tester.pumpAndSettle();
      expect(find.textContaining('OGA / OA'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets(
      'ADMIN_EVENTO navigation omits Asistencia tab and keeps Inicio, Eventos, Gestores, Perfil',
      (tester) async {
    await pumpHomeForRole(tester, UserRole.ADMIN_EVENTO);

    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(
        find.widgetWithText(NavigationDestination, 'Inicio'), findsOneWidget);
    expect(
        find.widgetWithText(NavigationDestination, 'Eventos'), findsOneWidget);
    expect(
        find.widgetWithText(NavigationDestination, 'Gestores'), findsOneWidget);
    expect(
        find.widgetWithText(NavigationDestination, 'Perfil'), findsOneWidget);
    expect(
        find.widgetWithText(NavigationDestination, 'Asistencia'), findsNothing);
    expect(
        find.widgetWithText(NavigationDestination, 'Personal'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('Gestor has 3 tabs without Asistentes and opens assigned QR',
      (tester) async {
    await pumpHomeForRole(tester, UserRole.GESTOR_EVENTO);
    expect(find.byType(NavigationDestination), findsNWidgets(3));
    expect(find.widgetWithText(NavigationDestination, 'Inicio'), findsOneWidget);
    expect(find.widgetWithText(NavigationDestination, 'Eventos'), findsOneWidget);
    expect(find.widgetWithText(NavigationDestination, 'Perfil'), findsOneWidget);
    expect(find.text('Asistentes'), findsNothing);
    expect(find.text('Asistencia'), findsNothing);
    final qr = find.text('Mostrar QR del evento');
    await tester.ensureVisible(qr);
    await tester.tap(qr);
    await tester.pumpAndSettle();
    expect(find.byType(EventQrGeneratorScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('USER retains Asistencia tab', (tester) async {
    await pumpHomeForRole(tester, UserRole.USER);
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(find.widgetWithText(NavigationDestination, 'Asistencia'),
        findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('SUPERVISOR retains Asistencia tab', (tester) async {
    await pumpHomeForRole(tester, UserRole.SUPERVISOR);
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(find.widgetWithText(NavigationDestination, 'Asistencia'),
        findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('ADMIN retains 5 tabs including Asistencia and Usuarios',
      (tester) async {
    await pumpHomeForRole(tester, UserRole.ADMIN);

    expect(find.text('¡Hola, Usuario!'), findsOneWidget);
    expect(
      find.text('Conectado al servidor ·\nSincronización activa'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Supervisa la asistencia institucional'),
      findsOneWidget,
    );
    expect(find.text('SOCIODIVERSIDAD'), findsOneWidget);
    expect(find.text('Turno'), findsOneWidget);
    expect(find.text('Tiempo completo'), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);
    expect(find.text('Escanear QR Asistente'), findsNothing);
    await tester.ensureVisible(find.text('Generar QR de Evento'));
    await tester.tap(find.text('Generar QR de Evento'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(EventQrGeneratorScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.ensureVisible(find.text('Generar QR de Asistencia'));
    await tester.tap(find.text('Generar QR de Asistencia'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.widget<QrDisplayScreen>(find.byType(QrDisplayScreen)).mode,
        QrMode.attendance);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(NavigationDestination), findsNWidgets(5));
    expect(
        find.widgetWithText(NavigationDestination, 'Inicio'), findsOneWidget);
    expect(
        find.widgetWithText(NavigationDestination, 'Eventos'), findsOneWidget);
    expect(find.widgetWithText(NavigationDestination, 'Asistencia'),
        findsOneWidget);
    expect(
        find.widgetWithText(NavigationDestination, 'Usuarios'), findsOneWidget);
    expect(
        find.widgetWithText(NavigationDestination, 'Perfil'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('Admin opens the daily roster without a back arrow and returns via Inicio tab', (tester) async {
    await pumpHomeForRole(tester, UserRole.ADMIN);
    await tester.tap(find.text('Asistencia'));
    await tester.pumpAndSettle();
    expect(find.byType(AdminAttendanceTab), findsOneWidget);
    expect(find.descendant(of: find.byType(AdminAttendanceTab),
        matching: find.byType(DashboardUserHeader)), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back_rounded), findsNothing);
    expect(find.byTooltip('Volver'), findsNothing);
    await tester.tap(find.text('Inicio'));
    await tester.pumpAndSettle();
    expect(find.byType(AdminAttendanceTab), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
