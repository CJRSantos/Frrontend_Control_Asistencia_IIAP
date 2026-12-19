import 'dart:async';
import 'package:control_asistencia/screens/splash_gate_screen.dart';
import 'package:control_asistencia/services/app_startup.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'SplashGateScreen renders Control Asistencia design and navigates on startup',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final sessionCompleter = Completer<void>();
      final readyCompleter = Completer<void>();
      AppStartup.sessionReady = sessionCompleter.future;
      AppStartup.ready = readyCompleter.future;

      await tester.pumpWidget(
        MaterialApp(
          home: SplashGateScreen(
            minDisplayDuration: Duration.zero,
            loginBuilder: (_) =>
                const Scaffold(body: Text('Login destino')),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Control Asistencia'), findsOneWidget);
      expect(find.text('Control de asistencia y eventos'), findsOneWidget);
      expect(find.text('Iniciando entorno seguro...'), findsOneWidget);
      expect(find.text('v1.0.0'), findsOneWidget);
      expect(find.byIcon(Icons.qr_code_2_rounded), findsOneWidget);

      sessionCompleter.complete();
      await tester.pump();
      readyCompleter.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      expect(find.text('Login destino'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
