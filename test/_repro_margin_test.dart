import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:control_asistencia/models/user_model.dart';
import 'package:control_asistencia/services/storage_service.dart';
import 'package:control_asistencia/services/theme_service.dart';
import 'package:control_asistencia/services/wallpaper_service.dart';
import 'package:control_asistencia/screens/home_screen.dart';

void main() {
  testWidgets('repro margin assertion', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await StorageService.init();
    await ThemeService.init();
    await WallpaperService.init();

    StorageService.currentUserNotifier.value = UserModel(
      id: 'u1',
      fullName: 'Carlos Test',
      email: 'test@iiap.gob.pe',
      role: UserRole.USER,
    );

    await tester.pumpWidget(
      MaterialApp(
        themeMode: ThemeMode.dark,
        darkTheme: ThemeData.dark(useMaterial3: true),
        home: const HomeScreen(),
      ),
    );
    await tester.pump();
  });
}
