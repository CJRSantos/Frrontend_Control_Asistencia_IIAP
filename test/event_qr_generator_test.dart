import 'dart:async';

import 'package:control_asistencia/models/event_model.dart';
import 'package:control_asistencia/models/user_model.dart';
import 'package:control_asistencia/screens/events/event_qr_generator_screen.dart';
import 'package:control_asistencia/services/connectivity_service.dart';
import 'package:control_asistencia/services/event_service.dart';
import 'package:control_asistencia/services/storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

void main() {
  for (final role in [UserRole.ADMIN_EVENTO, UserRole.ADMIN, UserRole.GESTOR_EVENTO]) {
    testWidgets(
        '$role changes the QR and count when a different event is chosen',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(374, 886);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final previousUser = StorageService.currentUser;
      final previousEvents = EventService.eventsNotifier.value;
      final previousOnline = ConnectivityService.isOnline;
      addTearDown(() {
        StorageService.currentUserNotifier.value = previousUser;
        EventService.eventsNotifier.value = previousEvents;
        ConnectivityService.isOnlineNotifier.value = previousOnline;
      });
      final admin = UserModel(
        id: 'admin',
        email: 'admin@example.com',
        fullName: 'Admin de prueba',
        role: role,
      );
      final now = DateTime.now();
      EventModel event(
              String id, String title, EventModality mode, int count) =>
          EventModel(
            id: id,
            title: title,
            description: '',
            location: 'Auditorio',
            startDate: now.subtract(const Duration(minutes: 5)),
            endDate: now.add(const Duration(hours: 1)),
            type: EventType.REUNION,
            modality: mode,
            managerIds: [admin.id],
            createdById: 'other-organizer',
            createdByName: admin.fullName,
            createdByRole: admin.role.name,
            createdAt: now,
            attendeesCount: count,
          );

      final hybrid =
          event('hybrid', 'Avance al 100%', EventModality.hibrido, 21);
      final virtual =
          event('virtual', 'Sesión virtual', EventModality.virtual, 8)
              .copyWith(managerIds: const [], createdById: admin.id);
      StorageService.currentUserNotifier.value = admin;
      ConnectivityService.isOnlineNotifier.value = false;
      EventService.eventsNotifier.value = [
        hybrid,
        virtual,
        event('cancelled', 'Cancelado', EventModality.presencial, 2)
            .copyWith(status: EventStatus.CANCELLED),
      ];
      await tester.pumpWidget(const MaterialApp(home: EventQrGeneratorScreen()));
      await tester.pump(const Duration(seconds: 6));
      expect(find.text('Seleccionar'), findsOneWidget);
      expect(find.byType(QrImageView), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());

      await tester.pumpWidget(const MaterialApp(
        home: EventQrGeneratorScreen(initialEventId: 'hybrid'),
      ));

      String payload() =>
          (tester.widget<QrImageView>(find.byType(QrImageView)).key!
                  as ValueKey<String>)
              .value;
      final first = payload();
      expect(first, startsWith('IIAP-EVT-hybrid?'));
      expect(Uri.parse(first).queryParameters['title'], 'Avance al 100%');
      expect(find.text('21 asistentes'), findsOneWidget);
      expect(find.text('Híbrido'), findsOneWidget);

      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      expect(find.text('Cancelado · Presencial'), findsNothing);
      await tester.tap(find.text('Sesión virtual · Virtual').last);
      await tester.pumpAndSettle();
      final selected = payload();
      expect(selected, startsWith('IIAP-EVT-virtual?'));
      expect(find.text('8 asistentes'), findsOneWidget);
      expect(find.text('Virtual'), findsOneWidget);

      final regenerate = find.text('Regenerar código QR');
      await tester.ensureVisible(regenerate);
      await tester.pumpAndSettle();
      await tester.tap(regenerate);
      await tester.pump();
      expect(payload(), startsWith('IIAP-EVT-virtual?'));
      expect(payload(), isNot(selected));
      expect(find.text('No se pudo generar el código QR.'), findsNothing);

      EventService.eventsNotifier.value = [
        hybrid,
        virtual.copyWith(attendeesCount: 9)
      ];
      await tester.pump();
      expect(find.text('9 asistentes'), findsOneWidget);

      const channel = MethodChannel('pe.gob.iiap.attendance/qr_share');
      final messenger = tester.binding.defaultBinaryMessenger;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final share = find.text('Compartir código');
      await tester.ensureVisible(share);
      await tester.pumpAndSettle();
      final call = await tester.runAsync(() async {
        final shared = Completer<MethodCall>();
        messenger.setMockMethodCallHandler(channel, (call) async {
          shared.complete(call);
          return null;
        });
        await tester.tap(share);
        return shared.future.timeout(const Duration(seconds: 5));
      });
      expect(call?.method, 'shareQrImage');
      expect(call?.arguments['fileName'], 'evento_virtual.png');
      final bytes = call?.arguments['image'] as Uint8List;
      expect(bytes.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        final attempted = Completer<void>();
        messenger.setMockMethodCallHandler(channel, (_) async {
          attempted.complete();
          throw PlatformException(code: 'SHARE_FAILED');
        });
        await tester.tap(share);
        await attempted.future.timeout(const Duration(seconds: 5));
      });
      await tester.pumpAndSettle();
      expect(
          find.text('No se pudo compartir el código QR. Inténtalo nuevamente.'),
          findsOneWidget);
      expect(share, findsOneWidget);

      tester.view.physicalSize = const Size(320, 640);
      final longEvent = virtual.copyWith(
        title:
            'Jornada institucional de capacitación y evaluación de asistentes',
        location: 'Auditorio de conferencias del IIAP en la Amazonía Peruana',
      );
      EventService.eventsNotifier.value = [longEvent];
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        builder: (context, child) => MediaQuery(
          data:
              MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(2)),
          child: child!,
        ),
        home: const EventQrGeneratorScreen(initialEventId: 'virtual'),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Activo'), findsOneWidget);
      expect(find.text(longEvent.title), findsOneWidget);
      await tester.ensureVisible(find.text('Ver evento'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      EventService.eventsNotifier.value = [];
      await tester.pumpAndSettle();
      expect(find.byType(QrImageView), findsNothing);
      expect(
          find.text(
              'Estás sin conexión y no hay eventos guardados disponibles.'),
          findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
