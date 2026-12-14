import 'package:control_asistencia/models/user_model.dart';
import 'package:control_asistencia/screens/home_screen.dart';
import 'package:control_asistencia/services/storage_service.dart';
import 'package:control_asistencia/services/theme_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> pumpHomeForRole(WidgetTester tester, UserRole role) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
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

  testWidgets('ADMIN_EVENTO navigation omits Asistencia tab and keeps Inicio, Eventos, Gestores, Perfil',
      (tester) async {
    await pumpHomeForRole(tester, UserRole.ADMIN_EVENTO);

    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(find.widgetWithText(NavigationDestination, 'Inicio'), findsOneWidget);
    expect(find.widgetWithText(NavigationDestination, 'Eventos'), findsOneWidget);
    expect(find.widgetWithText(NavigationDestination, 'Gestores'), findsOneWidget);
    expect(find.widgetWithText(NavigationDestination, 'Perfil'), findsOneWidget);
    expect(find.widgetWithText(NavigationDestination, 'Asistencia'), findsNothing);
    expect(find.widgetWithText(NavigationDestination, 'Personal'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('USER retains Asistencia tab', (tester) async {
    await pumpHomeForRole(tester, UserRole.USER);
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(find.widgetWithText(NavigationDestination, 'Asistencia'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('SUPERVISOR retains Asistencia tab', (tester) async {
    await pumpHomeForRole(tester, UserRole.SUPERVISOR);
    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(find.widgetWithText(NavigationDestination, 'Asistencia'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('ADMIN retains 5 tabs including Asistencia and Personal', (tester) async {
    await pumpHomeForRole(tester, UserRole.ADMIN);

    expect(find.byType(NavigationDestination), findsNWidgets(5));
    expect(find.widgetWithText(NavigationDestination, 'Inicio'), findsOneWidget);
    expect(find.widgetWithText(NavigationDestination, 'Eventos'), findsOneWidget);
    expect(find.widgetWithText(NavigationDestination, 'Asistencia'), findsOneWidget);
    expect(find.widgetWithText(NavigationDestination, 'Personal'), findsOneWidget);
    expect(find.widgetWithText(NavigationDestination, 'Perfil'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
