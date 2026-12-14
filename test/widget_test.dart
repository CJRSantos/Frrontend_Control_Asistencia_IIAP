import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:control_asistencia/models/user_model.dart';
import 'package:control_asistencia/widgets/dashboard_user_header.dart';

void main() {
  testWidgets('DashboardUserHeader renders user name and role subtitle',
      (WidgetTester tester) async {
    final user = UserModel(
      id: 'u1',
      fullName: 'Juan Pérez',
      email: 'juan@iiap.gob.pe',
      role: UserRole.ADMIN_EVENTO,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DashboardUserHeader(
            user: user,
            subtitle: 'Administrador de Eventos',
            isOnline: true,
          ),
        ),
      ),
    );

    expect(find.text('Juan Pérez'), findsOneWidget);
    expect(find.text('Administrador de Eventos'), findsOneWidget);
    expect(find.text('En línea'), findsOneWidget);
  });
}
