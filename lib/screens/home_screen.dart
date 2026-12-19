import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/user_model.dart';
import '../services/storage_service.dart';
import '../services/auth_service.dart';
import 'tabs/dashboard_tab.dart';
import 'tabs/attendance_tab.dart';
import 'tabs/admin_attendance_tab.dart';
import 'tabs/users_tab.dart';
import 'tabs/event_admin_events_tab.dart';
import 'tabs/event_managers_tab.dart';
import 'tabs/profile_tab.dart';
import 'events/events_list_screen.dart';
import '../services/theme_service.dart';
import '../services/notification_service.dart';
import '../services/quick_actions_service.dart';
import '../services/event_service.dart';
import '../utils/responsive.dart';
import '../widgets/app_cached_avatar.dart';
import '../widgets/app_toast.dart';

class HomeScreen extends StatefulWidget {
  static final ValueNotifier<int> currentTabNotifier = ValueNotifier<int>(0);
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _currentIndex = 0;
  final Set<int> _activatedTabs = {0};
  final List<int> _tabHistory = [0];
  final ScrollController _navScrollController = ScrollController();
  DateTime? _lastBackPressTime;
  Timer? _syncTimer;
  bool _isSyncing = false;

  void _onExternalTabSelect() {
    if (mounted) {
      _selectTab(HomeScreen.currentTabNotifier.value);
    }
  }

  void _selectTab(int index) {
    if (_currentIndex == index) return;
    setState(() {
      _currentIndex = index;
      _activatedTabs.add(index);
      _tabHistory.remove(index);
      _tabHistory.add(index);
    });
    if (HomeScreen.currentTabNotifier.value != index) {
      HomeScreen.currentTabNotifier.value = index;
    }
    // Centrar suavemente el elemento seleccionado si la barra inferior es desplazable
    if (_navScrollController.hasClients) {
      const itemWidth = 84.0;
      final screenWidth = MediaQuery.sizeOf(context).width;
      final targetOffset = (index * itemWidth) + (itemWidth / 2) - (screenWidth / 2);
      _navScrollController.animateTo(
        targetOffset.clamp(0.0, _navScrollController.position.maxScrollExtent),
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  bool _handleBackPress() {
    // 1. Si hay pestañas previas navegadas, volver a la anterior de forma natural
    if (_tabHistory.length > 1) {
      setState(() {
        _tabHistory.removeLast();
        _currentIndex = _tabHistory.isNotEmpty ? _tabHistory.last : 0;
      });
      return false; // Consumido exitosamente dentro de las pestañas
    } else if (_currentIndex != 0) {
      setState(() {
        _currentIndex = 0;
        _tabHistory.clear();
        _tabHistory.add(0);
      });
      return false; // Regresado a la vista principal Inicio
    }

    // 2. Si ya estamos en Inicio, evitar cierres accidentales requiriendo confirmación
    final now = DateTime.now();
    if (_lastBackPressTime == null || now.difference(_lastBackPressTime!) > const Duration(seconds: 2)) {
      _lastBackPressTime = now;
      AppToast.show(
        context,
        title: 'Presiona nuevamente para salir',
        subtitle: 'Usa el botón o gesto atrás otra vez para cerrar la aplicación',
        icon: Icons.exit_to_app_rounded,
        accentColor: const Color(0xFF10B981),
      );
      return false; // Esperando confirmación en 2 segundos
    }

    return true; // Confirmado, permitir salida limpia
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HomeScreen.currentTabNotifier.addListener(_onExternalTabSelect);
    EventService.newEventAlertNotifier.addListener(_onNewEventAlert);
    EventService.startLiveSync();
    _startSyncTimer();
    NotificationService.checkAndTriggerCheckoutReminder();

    // Sesión persistente offline-first:
    // El usuario ya ve y usa la app de inmediato con sus datos locales.
    // En segundo plano verificamos y refrescamos el token con el backend.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _validateSessionInBackground();
      QuickActionsService.checkAndConsumePendingAction();
    });
  }

  void _onNewEventAlert() {
    final newEvt = EventService.newEventAlertNotifier.value;
    if (newEvt != null && mounted) {
      AppToast.show(
        context,
        title: '📢 ¡Nuevo Evento Creado!',
        subtitle: '${newEvt.title} (${newEvt.type.displayName})',
        icon: Icons.event_available_rounded,
        accentColor: const Color(0xFF10B981),
      );
    }
  }

  Future<void> _validateSessionInBackground() async {
    try {
      // Revalidación y actualización silenciosa de perfil en segundo plano
      await AuthService.validateSessionInBackground();
      // NO expulsamos al usuario al Login al abrir la app.
      // La persistencia de sesión se mantiene activa de forma permanente estilo redes sociales.
    } catch (_) {
      // Ignorar errores transitorios de red para mantener la sesión offline
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    HomeScreen.currentTabNotifier.removeListener(_onExternalTabSelect);
    EventService.newEventAlertNotifier.removeListener(_onNewEventAlert);
    EventService.stopLiveSync();
    _syncTimer?.cancel();
    _navScrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      EventService.startLiveSync();
      _startSyncTimer();
      _syncProfile();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      EventService.stopLiveSync();
      _syncTimer?.cancel();
    }
  }

  void _startSyncTimer() {
    _syncTimer?.cancel();
    // Intervalo saludable de 45 segundos para sincronizar rol y estado sin saturar
    _syncTimer = Timer.periodic(const Duration(seconds: 45), (_) {
      _syncProfile();
    });
  }

  Future<void> _syncProfile() async {
    if (_isSyncing) return;
    _isSyncing = true;
    try {
      NotificationService.checkAndTriggerCheckoutReminder();
      EventService.syncPendingEventData();
      final oldUser = StorageService.currentUser;
      final newUser = await AuthService.getProfile();
      if (!mounted) return;

      final wasSupervisor = oldUser?.isSupervisor == true;
      final isNowSupervisor = newUser.isSupervisor == true;
      final wasAdmin = oldUser?.isAdmin == true;
      final isNowAdmin = newUser.isAdmin == true;

      // 1. Detectar revocación de cargo de supervisor en tiempo real
      if (wasSupervisor && !isNowSupervisor && !isNowAdmin) {
        AppToast.show(
          context,
          title: 'Cargo de supervisor concluido',
          subtitle: 'Has pasado automáticamente a tu vista normal de Colaborador.',
          icon: Icons.person_outline_rounded,
          accentColor: const Color(0xFF64748B),
        );
      } else if (!wasSupervisor && !wasAdmin && isNowSupervisor) {
        // 2. Detectar asignación de supervisor en segundo plano
        AppToast.show(
          context,
          title: '¡Ahora eres Supervisor!',
          subtitle: 'Se han habilitado tus permisos para generar QR y supervisar.',
          icon: Icons.verified_rounded,
          accentColor: const Color(0xFF15803D),
        );
      }
    } catch (_) {
      // Silencioso: la sesión se mantiene intacta bajo cualquier circunstancia
    } finally {
      _isSyncing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        final shouldExit = _handleBackPress();
        if (shouldExit) {
          SystemNavigator.pop();
        }
      },
      child: ValueListenableBuilder<UserModel?>(
      valueListenable: StorageService.currentUserNotifier,
      builder: (context, user, _) {
        final currentUser = user ?? StorageService.currentUser;
        final isAdmin = currentUser?.isAdmin == true;
        final manager = currentUser?.role == UserRole.GESTOR_EVENTO;
        final isEventAdmin = currentUser?.role == UserRole.ADMIN_EVENTO;

        final List<Widget> pages;
        final List<NavigationDestination> destinations;

        if (isEventAdmin) {
          // Admin de Eventos: Inicio, Eventos, Gestores, Perfil (sin Asistencia)
          pages = [
            DashboardTab(
              key: const ValueKey('tab_dashboard'),
              onNavigateToProfile: () => _selectTab(3),
            ),
            _activatedTabs.contains(1)
                ? const EventAdminEventsTab(
                    key: ValueKey('tab_event_admin_events'),
                  )
                : const SizedBox.shrink(key: ValueKey('tab_events_placeholder')),
            _activatedTabs.contains(2)
                ? const EventManagersTab(
                    key: ValueKey('tab_event_managers'),
                  )
                : const SizedBox.shrink(key: ValueKey('tab_event_managers_placeholder')),
            _activatedTabs.contains(3)
                ? const ProfileTab(key: ValueKey('tab_profile'))
                : const SizedBox.shrink(key: ValueKey('tab_profile_placeholder')),
          ];

          destinations = const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'Inicio',
            ),
            NavigationDestination(
              icon: Icon(Icons.event_outlined),
              selectedIcon: Icon(Icons.event_rounded),
              label: 'Eventos',
            ),
            NavigationDestination(
              icon: Icon(Icons.groups_outlined),
              selectedIcon: Icon(Icons.groups_rounded),
              label: 'Gestores',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline_rounded),
              selectedIcon: Icon(Icons.person_rounded),
              label: 'Perfil',
            ),
          ];
        } else if (isAdmin) {
          pages = [
            DashboardTab(
              key: const ValueKey('tab_dashboard'),
              onNavigateToProfile: () => _selectTab(4),
            ),
            _activatedTabs.contains(1)
                ? const EventsListScreen(key: ValueKey('tab_events'))
                : const SizedBox.shrink(key: ValueKey('tab_events_placeholder')),
            _activatedTabs.contains(2)
                ? AdminAttendanceTab(
                    key: ValueKey('admin_attendance_${currentUser?.id}'),
                    active: _currentIndex == 2,
                  )
                : const SizedBox.shrink(key: ValueKey('tab_attendance_placeholder')),
            _activatedTabs.contains(3)
                ? const UsersTab(key: ValueKey('tab_users'))
                : const SizedBox.shrink(key: ValueKey('tab_users_placeholder')),
            _activatedTabs.contains(4)
                ? const ProfileTab(key: ValueKey('tab_profile'))
                : const SizedBox.shrink(key: ValueKey('tab_profile_placeholder')),
          ];

          destinations = const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'Inicio',
            ),
            NavigationDestination(
              icon: Icon(Icons.event_outlined),
              selectedIcon: Icon(Icons.event_rounded),
              label: 'Eventos',
            ),
            NavigationDestination(
              icon: Icon(Icons.access_time_rounded),
              selectedIcon: Icon(Icons.access_time_filled_rounded),
              label: 'Asistencia',
            ),
            NavigationDestination(
              icon: Icon(Icons.groups_outlined),
              selectedIcon: Icon(Icons.groups_rounded),
              label: 'Usuarios',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline_rounded),
              selectedIcon: Icon(Icons.person_rounded),
              label: 'Perfil',
            ),
          ];
        } else if (manager) {
          // Gestor de Eventos: Inicio, Eventos, Perfil (sin Asistentes ni Asistencia)
          pages = [
            DashboardTab(
              key: const ValueKey('tab_dashboard'),
              onTab: _selectTab,
              onNavigateToProfile: () => _selectTab(2),
            ),
            _activatedTabs.contains(1)
                ? const EventsListScreen(key: ValueKey('tab_events'))
                : const SizedBox.shrink(key: ValueKey('tab_events_placeholder')),
            _activatedTabs.contains(2)
                ? const ProfileTab(key: ValueKey('tab_profile'))
                : const SizedBox.shrink(key: ValueKey('tab_profile_placeholder')),
          ];

          destinations = const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'Inicio',
            ),
            NavigationDestination(
              icon: Icon(Icons.event_outlined),
              selectedIcon: Icon(Icons.event_rounded),
              label: 'Eventos',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline_rounded),
              selectedIcon: Icon(Icons.person_rounded),
              label: 'Perfil',
            ),
          ];
        } else {
          // Supervisor y Colaborador regular: Inicio, Eventos, Asistencia, Perfil
          pages = [
            DashboardTab(
              key: const ValueKey('tab_dashboard'),
              onTab: _selectTab,
              onNavigateToProfile: () => _selectTab(3),
            ),
            _activatedTabs.contains(1)
                ? const EventsListScreen(key: ValueKey('tab_events'))
                : const SizedBox.shrink(key: ValueKey('tab_events_placeholder')),
            _activatedTabs.contains(2)
                ? const AttendanceTab(key: ValueKey('tab_attendance'))
                : const SizedBox.shrink(key: ValueKey('tab_attendance_placeholder')),
            _activatedTabs.contains(3)
                ? const ProfileTab(key: ValueKey('tab_profile'))
                : const SizedBox.shrink(key: ValueKey('tab_profile_placeholder')),
          ];

          destinations = const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'Inicio',
            ),
            NavigationDestination(
              icon: Icon(Icons.event_outlined),
              selectedIcon: Icon(Icons.event_rounded),
              label: 'Eventos',
            ),
            NavigationDestination(
              icon: Icon(Icons.access_time_rounded),
              selectedIcon: Icon(Icons.access_time_filled_rounded),
              label: 'Asistencia',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline_rounded),
              selectedIcon: Icon(Icons.person_rounded),
              label: 'Perfil',
            ),
          ];
        }

        // Asegurar que el índice no sobrepase si cambia el rol
        final safeIndex = _currentIndex >= pages.length ? 0 : _currentIndex;
        final isDesktop = Responsive.isDesktop(context);
        final isDark = Theme.of(context).brightness == Brightness.dark;

        // VISTA ESCRITORIO (Windows, macOS, Web, Pantallas anchas): Sidebar lateral NavigationRail
        if (isDesktop) {
          final isWide = Responsive.isWideScreen(context);
          return Scaffold(
            body: Row(
              children: [
                Container(
                  width: isWide ? 210 : 72,
                  color: ThemeService.cardBg(context),
                  child: Column(
                    children: [
                      Expanded(
                        child: NavigationRail(
                          selectedIndex: safeIndex,
                          onDestinationSelected: _selectTab,
                          backgroundColor: Colors.transparent,
                          indicatorColor: ThemeService.containerColor(context),
                          extended: isWide,
                          minWidth: 72,
                          minExtendedWidth: 210,
                          leading: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 20, 12, 16),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: ThemeService.primaryColor(context).withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(
                                    Icons.fingerprint_rounded,
                                    color: ThemeService.primaryColor(context),
                                    size: 26,
                                  ),
                                ),
                                if (isWide) ...[
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          'IIAP Asistencia',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                            color: isDark ? Colors.white : const Color(0xFF0F172A),
                                          ),
                                        ),
                                        Text(
                                          currentUser?.fullName ?? '',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: Color(0xFF64748B),
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          destinations: destinations.map((d) {
                            return NavigationRailDestination(
                              icon: d.icon,
                              selectedIcon: d.selectedIcon ?? d.icon,
                              label: Text(
                                d.label,
                                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 6),
                            );
                          }).toList(),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 20, top: 8),
                        child: Center(
                          child: Tooltip(
                            message: 'Ver mi Perfil (${currentUser?.fullName ?? ""})',
                            child: InkWell(
                              borderRadius: BorderRadius.circular(22),
                              onTap: () {
                                _selectTab(pages.length - 1);
                              },
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: AppCachedAvatar(
                                  size: 36,
                                  imageUrl: currentUser?.photoUrl,
                                  name: currentUser?.fullName ?? 'U',
                                  backgroundColor: ThemeService.primaryColor(context),
                                  textColor: ThemeService.onPrimaryColor(context),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const VerticalDivider(thickness: 1, width: 1),
                Expanded(
                  child: IndexedStack(
                    index: safeIndex,
                    children: pages,
                  ),
                ),
              ],
            ),
          );
        }

        // VISTA MÓVIL (Celulares): BottomNavigationBar estándar
        return Scaffold(
          body: IndexedStack(
            index: safeIndex,
            children: pages,
          ),
          bottomNavigationBar: destinations.length > 4
              ? Container(
                  color: ThemeService.cardBg(context),
                  child: SingleChildScrollView(
                    controller: _navScrollController,
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    child: SizedBox(
                      width: math.max(MediaQuery.sizeOf(context).width, destinations.length * 84.0),
                      child: NavigationBar(
                        selectedIndex: safeIndex,
                        onDestinationSelected: _selectTab,
                        backgroundColor: Colors.transparent,
                        indicatorColor: ThemeService.containerColor(context),
                        elevation: 0,
                        destinations: destinations,
                      ),
                    ),
                  ),
                )
              : NavigationBar(
                  height: manager ? 64 : null,
                  selectedIndex: safeIndex,
                  onDestinationSelected: _selectTab,
                  backgroundColor: ThemeService.cardBg(context),
                  indicatorColor: manager ? Colors.transparent : ThemeService.containerColor(context),
                  elevation: 2,
                  destinations: destinations,
                ),
        );
      },
      ),
    );
  }
}
