import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'config/api_config.dart';
import 'services/theme_service.dart';
import 'services/app_startup.dart';
import 'services/wallpaper_service.dart';
import 'services/storage_service.dart';
import 'services/attendance_service.dart';
import 'services/schedule_service.dart';
import 'services/connectivity_service.dart';
import 'services/notification_service.dart';
import 'services/quick_actions_service.dart';
import 'services/offline_sync_service.dart';
import 'screens/splash_gate_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Asegurar que la barra superior del celular (batería, hora, internet) NUNCA se oculte en toda la app
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: SystemUiOverlay.values);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
    ),
  );

  // Iniciar la restauración esencial sin bloquear el primer renderizado.
  AppStartup.sessionReady = () async {
    await Future.wait<void>([
      StorageService.init(),
      ApiConfig.init(),
    ]);
  }();
  AppStartup.ready = () async {
    await AppStartup.sessionReady;
    await Future.wait<void>([
      ThemeService.init(),
      WallpaperService.init(),
    ]);
  }();

  runApp(const MyApp());

  // Servicios secundarios en segundo plano (diferidos al primer frame para renderizado inmediato a 60/120 FPS)
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(() async {
      await AppStartup.ready;
      await Future.wait<void>([
        AttendanceService.init(),
        OfflineSyncService.init(),
      ]);
      ConnectivityService.init();
      ScheduleService.init();
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        // Reintentar al volver al primer plano si se interrumpió el arranque.
        AppLifecycleListener(onResume: () => unawaited(NotificationService.init()));
      }
      unawaited(NotificationService.init());
      QuickActionsService.init();
    }());
  });
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        ThemeService.themeModeNotifier,
        ThemeService.accentColorNotifier,
        WallpaperService.hasWallpaperNotifier,
      ]),
      builder: (context, _) {
        final accent = ThemeService.currentAccent;
        final hasWallpaper = WallpaperService.currentWallpaper.hasWallpaper;
        return MaterialApp(
          navigatorKey: StorageService.navigatorKey,
          title: 'IIAP Asistencia',
          debugShowCheckedModeBanner: false,
          themeAnimationDuration: Duration.zero,
          locale: const Locale('es', 'ES'),
          supportedLocales: const [
            Locale('es', 'ES'),
            Locale('es'),
          ],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          themeMode: ThemeService.themeModeNotifier.value,
          theme: ThemeData(
            brightness: Brightness.light,
            primaryColor: accent.lightPrimary,
            scaffoldBackgroundColor: hasWallpaper
                ? Colors.transparent
                : accent.lightScaffoldBg,
            cardColor: accent.lightCardBg,
            dividerColor: accent.lightCardBorder,
            snackBarTheme: const SnackBarThemeData(
              backgroundColor: Color(0xFF102027),
              contentTextStyle: TextStyle(color: Colors.white),
              actionTextColor: Colors.white,
            ),
            colorScheme: ColorScheme.fromSeed(
              seedColor: accent.lightPrimary,
              primary: accent.lightPrimary,
              onPrimary: ThemeService.onColor(accent.lightPrimary),
              secondary: accent.accentSample,
              onSecondary: ThemeService.onColor(accent.accentSample),
              surface: accent.lightCardBg,
              onSurface: const Color(0xFF0F172A),
              primaryContainer: accent.lightContainer,
              onPrimaryContainer: ThemeService.onColor(accent.lightContainer),
              brightness: Brightness.light,
            ),
            navigationBarTheme: NavigationBarThemeData(
              backgroundColor: hasWallpaper
                  ? Colors.white.withValues(alpha: 0.9)
                  : accent.lightCardBg,
              indicatorColor: accent.lightPrimary.withValues(alpha: 0.18),
              iconTheme: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) {
                  return IconThemeData(color: accent.lightPrimary);
                }
                return const IconThemeData(color: Color(0xFF64748B));
              }),
              labelTextStyle: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) {
                  return TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: accent.lightPrimary,
                  );
                }
                return const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF64748B),
                );
              }),
            ),
            elevatedButtonTheme: ElevatedButtonThemeData(
              style: ElevatedButton.styleFrom(
                backgroundColor: accent.lightPrimary,
                foregroundColor: ThemeService.onColor(accent.lightPrimary),
                disabledBackgroundColor: accent.lightPrimary.withValues(alpha: 0.36),
                disabledForegroundColor:
                    ThemeService.onColor(accent.lightPrimary).withValues(alpha: 0.72),
                elevation: 2,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(
                backgroundColor: accent.lightPrimary,
                foregroundColor: ThemeService.onColor(accent.lightPrimary),
                disabledBackgroundColor: accent.lightPrimary.withValues(alpha: 0.36),
                disabledForegroundColor:
                    ThemeService.onColor(accent.lightPrimary).withValues(alpha: 0.72),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            textButtonTheme: TextButtonThemeData(
              style: TextButton.styleFrom(
                foregroundColor: accent.lightPrimary,
              ),
            ),
            outlinedButtonTheme: OutlinedButtonThemeData(
              style: OutlinedButton.styleFrom(
                foregroundColor: accent.lightPrimary,
                side: BorderSide(color: accent.lightPrimary.withValues(alpha: 0.75)),
              ),
            ),
            floatingActionButtonTheme: FloatingActionButtonThemeData(
              backgroundColor: accent.lightPrimary,
              foregroundColor: ThemeService.onColor(accent.lightPrimary),
            ),
            checkboxTheme: CheckboxThemeData(
              fillColor: WidgetStateProperty.resolveWith((states) =>
                  states.contains(WidgetState.selected) ? accent.lightPrimary : null),
              checkColor: WidgetStatePropertyAll(
                ThemeService.onColor(accent.lightPrimary),
              ),
            ),
            cardTheme: CardThemeData(
              color: hasWallpaper
                  ? Colors.white.withValues(alpha: 0.85)
                  : accent.lightCardBg,
              elevation: 2,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: accent.lightPrimary.withValues(alpha: 0.2),
                  width: 1,
                ),
              ),
            ),
            appBarTheme: AppBarTheme(
              backgroundColor: hasWallpaper
                  ? Colors.transparent
                  : accent.lightCardBg,
              foregroundColor: accent.lightPrimary,
              elevation: hasWallpaper ? 0 : 0.5,
              systemOverlayStyle: const SystemUiOverlayStyle(
                statusBarColor: Colors.transparent,
                statusBarIconBrightness: Brightness.dark,
                statusBarBrightness: Brightness.light,
              ),
            ),
            pageTransitionsTheme: const PageTransitionsTheme(
              builders: {
                TargetPlatform.android: CupertinoPageTransitionsBuilder(),
                TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
                TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
                TargetPlatform.windows: ZoomPageTransitionsBuilder(),
                TargetPlatform.linux: ZoomPageTransitionsBuilder(),
              },
            ),
            useMaterial3: true,
          ),
          darkTheme: ThemeData(
            brightness: Brightness.dark,
            primaryColor: accent.darkPrimary,
            scaffoldBackgroundColor: hasWallpaper
                ? Colors.transparent
                : accent.darkScaffoldBg,
            cardColor: accent.darkCardBg,
            dividerColor: accent.darkCardBorder,
            dialogTheme: DialogThemeData(
              backgroundColor: accent.darkCardBg,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: accent.darkCardBorder),
              ),
            ),
            bottomSheetTheme: BottomSheetThemeData(
              backgroundColor: accent.darkCardBg,
              modalBackgroundColor: accent.darkCardBg,
              surfaceTintColor: Colors.transparent,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
              ),
            ),
            popupMenuTheme: PopupMenuThemeData(
              color: accent.darkCardBg,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: accent.darkCardBorder),
              ),
            ),
            chipTheme: ChipThemeData(
              backgroundColor: accent.darkContainer.withValues(alpha: 0.48),
              selectedColor: accent.darkPrimary.withValues(alpha: 0.2),
              side: BorderSide(color: accent.darkCardBorder),
              labelStyle: TextStyle(color: accent.darkPrimary),
              secondaryLabelStyle: TextStyle(color: accent.darkPrimary),
              checkmarkColor: accent.darkPrimary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            inputDecorationTheme: InputDecorationTheme(
              filled: true,
              fillColor: accent.darkCardBg,
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: accent.darkCardBorder),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: accent.darkPrimary, width: 1.5),
              ),
              labelStyle: TextStyle(color: accent.darkPrimary),
              floatingLabelStyle: TextStyle(color: accent.darkPrimary),
              prefixIconColor: accent.darkPrimary,
              suffixIconColor: accent.darkPrimary,
            ),
            textButtonTheme: TextButtonThemeData(
              style: TextButton.styleFrom(foregroundColor: accent.darkPrimary),
            ),
            outlinedButtonTheme: OutlinedButtonThemeData(
              style: OutlinedButton.styleFrom(
                foregroundColor: accent.darkPrimary,
                side: BorderSide(color: accent.darkPrimary.withValues(alpha: 0.7)),
              ),
            ),
            iconButtonTheme: IconButtonThemeData(
              style: IconButton.styleFrom(foregroundColor: accent.darkPrimary),
            ),
            progressIndicatorTheme: ProgressIndicatorThemeData(color: accent.darkPrimary),
            checkboxTheme: CheckboxThemeData(
              fillColor: WidgetStateProperty.resolveWith((states) =>
                  states.contains(WidgetState.selected) ? accent.darkPrimary : null),
              checkColor: WidgetStatePropertyAll(
                ThemeService.onColor(accent.darkPrimary),
              ),
              side: BorderSide(color: accent.darkCardBorder),
            ),
            radioTheme: RadioThemeData(
              fillColor: WidgetStateProperty.resolveWith((_) => accent.darkPrimary),
            ),
            switchTheme: SwitchThemeData(
              thumbColor: WidgetStateProperty.resolveWith((states) =>
                  states.contains(WidgetState.selected) ? accent.darkPrimary : accent.darkCardBorder),
              trackColor: WidgetStateProperty.resolveWith((states) =>
                  states.contains(WidgetState.selected)
                      ? accent.darkPrimary.withValues(alpha: 0.35)
                      : accent.darkCardBg),
            ),
            sliderTheme: SliderThemeData(
              activeTrackColor: accent.darkPrimary,
              thumbColor: accent.darkPrimary,
              inactiveTrackColor: accent.darkCardBorder,
              overlayColor: accent.darkPrimary.withValues(alpha: 0.16),
            ),
            datePickerTheme: DatePickerThemeData(
              backgroundColor: accent.darkCardBg,
              surfaceTintColor: Colors.transparent,
              headerBackgroundColor: accent.darkContainer,
              headerForegroundColor: Colors.white,
              todayForegroundColor: WidgetStatePropertyAll(accent.darkPrimary),
              todayBackgroundColor: WidgetStatePropertyAll(
                accent.darkPrimary.withValues(alpha: 0.16),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: accent.darkCardBorder),
              ),
            ),
            timePickerTheme: TimePickerThemeData(
              backgroundColor: accent.darkCardBg,
              dialBackgroundColor: accent.darkContainer.withValues(alpha: 0.55),
              dialHandColor: accent.darkPrimary,
              hourMinuteColor: accent.darkContainer.withValues(alpha: 0.55),
              hourMinuteTextColor: Colors.white,
              entryModeIconColor: accent.darkPrimary,
              dayPeriodColor: accent.darkPrimary.withValues(alpha: 0.18),
              dayPeriodTextColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: accent.darkCardBorder),
              ),
            ),
            tabBarTheme: TabBarThemeData(
              labelColor: accent.darkPrimary,
              indicatorColor: accent.darkPrimary,
              unselectedLabelColor: const Color(0xFF94A3B8),
            ),
            listTileTheme: ListTileThemeData(
              iconColor: accent.darkPrimary,
              selectedColor: accent.darkPrimary,
              selectedTileColor: accent.darkPrimary.withValues(alpha: 0.12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            dividerTheme: DividerThemeData(
              color: accent.darkCardBorder,
              thickness: 1,
              space: 1,
            ),
            floatingActionButtonTheme: FloatingActionButtonThemeData(
              backgroundColor: accent.darkPrimary,
              foregroundColor: ThemeService.onColor(accent.darkPrimary),
            ),
            snackBarTheme: SnackBarThemeData(
              backgroundColor: accent.darkCardBg,
              contentTextStyle: const TextStyle(color: Colors.white),
              actionTextColor: accent.darkPrimary,
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: accent.darkCardBorder),
              ),
            ),
            colorScheme: ColorScheme.dark(
              primary: accent.darkPrimary,
              onPrimary: ThemeService.onColor(accent.darkPrimary),
              secondary: accent.accentSample,
              onSecondary: ThemeService.onColor(accent.accentSample),
              surface: accent.darkCardBg,
              onSurface: Colors.white,
              primaryContainer: accent.darkContainer,
              onPrimaryContainer: ThemeService.onColor(accent.darkContainer),
              brightness: Brightness.dark,
            ),
            navigationBarTheme: NavigationBarThemeData(
              backgroundColor: hasWallpaper
                  ? const Color(0xFF0C1316).withValues(alpha: 0.88)
                  : accent.darkCardBg,
              indicatorColor: accent.darkPrimary.withValues(alpha: 0.22),
              iconTheme: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) {
                  return IconThemeData(color: accent.darkPrimary);
                }
                return const IconThemeData(color: Color(0xFF94A3B8));
              }),
              labelTextStyle: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) {
                  return TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: accent.darkPrimary,
                  );
                }
                return const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF94A3B8),
                );
              }),
            ),
            elevatedButtonTheme: ElevatedButtonThemeData(
              style: ElevatedButton.styleFrom(
                backgroundColor: accent.darkPrimary,
                foregroundColor: ThemeService.onColor(accent.darkPrimary),
                disabledBackgroundColor: accent.darkPrimary.withValues(alpha: 0.36),
                disabledForegroundColor:
                    ThemeService.onColor(accent.darkPrimary).withValues(alpha: 0.72),
                elevation: 3,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(
                backgroundColor: accent.darkPrimary,
                foregroundColor: ThemeService.onColor(accent.darkPrimary),
                disabledBackgroundColor: accent.darkPrimary.withValues(alpha: 0.36),
                disabledForegroundColor:
                    ThemeService.onColor(accent.darkPrimary).withValues(alpha: 0.72),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            cardTheme: CardThemeData(
              color: hasWallpaper
                  ? const Color(0xFF0F171A).withValues(alpha: 0.8)
                  : accent.darkCardBg,
              elevation: 2,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(
                  color: accent.darkPrimary.withValues(alpha: 0.25),
                  width: 1,
                ),
              ),
            ),
            appBarTheme: AppBarTheme(
              backgroundColor: hasWallpaper
                  ? Colors.transparent
                  : accent.darkCardBg,
              foregroundColor: Colors.white,
              elevation: hasWallpaper ? 0 : 0.5,
              systemOverlayStyle: const SystemUiOverlayStyle(
                statusBarColor: Colors.transparent,
                statusBarIconBrightness: Brightness.light,
                statusBarBrightness: Brightness.dark,
              ),
            ),
            pageTransitionsTheme: const PageTransitionsTheme(
              builders: {
                TargetPlatform.android: CupertinoPageTransitionsBuilder(),
                TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
                TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
                TargetPlatform.windows: ZoomPageTransitionsBuilder(),
                TargetPlatform.linux: ZoomPageTransitionsBuilder(),
              },
            ),
            useMaterial3: true,
          ),
          builder: (context, child) {
            return WallpaperService.buildBackgroundContainer(
              context: context,
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: const SplashGateScreen(),
        );
      },
    );
  }
}
