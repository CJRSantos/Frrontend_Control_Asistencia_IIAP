import 'event_manager_home.dart';
import '../../widgets/dashboard_qr_card.dart';
import '../../widgets/dashboard_greeting.dart';
import 'dart:async';
import 'package:flutter/material.dart';

import '../../models/attendance_model.dart';
import '../../models/event_model.dart';
import '../../models/user_model.dart';
import '../../services/attendance_service.dart';
import '../../services/auth_service.dart';
import '../../services/connectivity_service.dart';
import '../../services/event_service.dart';
import '../../services/storage_service.dart';
import '../../services/theme_service.dart';
import '../../services/wallpaper_service.dart';
import '../../services/offline_sync_service.dart';
import '../../services/schedule_service.dart';
import '../../utils/responsive.dart';
import '../events/event_qr_generator_screen.dart';
import '../qr/qr_display_screen.dart';
import '../qr/qr_scanner_screen.dart';
import '../../widgets/app_cached_avatar.dart';
import '../../widgets/photo_viewer_dialog.dart';
import '../../widgets/dashboard_user_header.dart';
import 'event_admin_home.dart';

class DashboardTab extends StatefulWidget {
  final ValueChanged<int>? onTab;
  final VoidCallback? onNavigateToProfile;

  const DashboardTab({
    super.key,
    this.onNavigateToProfile,
    this.onTab,
  });

  @override
  State<DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends State<DashboardTab> {
  List<AttendanceModel> _todayRecords = [];
  Timer? _realtimeTimer;
  Timer? _clockTimer;
  bool _isRealtimeSyncing = false;

  @override
  void initState() {
    super.initState();
    _loadInitialData();
    _startRealtimeSync();
    _clockTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _realtimeTimer?.cancel();
    _clockTimer?.cancel();
    super.dispose();
  }

  void _startRealtimeSync() {
    _realtimeTimer?.cancel();
    // Sincronización escalable y fluida: 15s para soportar alta concurrencia de usuarios sin saturar la red ni el servidor
    _realtimeTimer = Timer.periodic(const Duration(seconds: 15), (_) async {
      if (!mounted || _isRealtimeSyncing) return;
      if (!ConnectivityService.isOnline) return;
      _isRealtimeSyncing = true;
      try {
        await _fetchAttendanceData();
      } finally {
        _isRealtimeSyncing = false;
      }
    });
  }

  Future<void> _loadInitialData() async {
    final isEventAdmin = StorageService.currentUser?.isGestorEvento == true;
    if (!isEventAdmin) {
      final cachedToday = AttendanceService.getCachedTodayRecords();
      if (mounted && cachedToday.isNotEmpty) {
        setState(() {
          _todayRecords = cachedToday;
        });
      }
      _fetchAttendanceData();
    }
    EventService.getEvents();
  }

  bool _areRecordsDifferent(List<AttendanceModel> oldList, List<AttendanceModel> newList) {
    if (oldList.length != newList.length) return true;
    if (oldList.isEmpty) return false;
    return oldList.first.id != newList.first.id || oldList.last.id != newList.last.id;
  }

  Future<void> _fetchAttendanceData() async {
    if (!mounted) return;
    if (StorageService.currentUser?.isGestorEvento == true) return;
    try {
      final records = await AttendanceService.getTodayRecords();
      if (mounted && _areRecordsDifferent(_todayRecords, records)) {
        setState(() {
          _todayRecords = records;
        });
      }
    } catch (_) {}
  }

  Future<void> _refreshAll() async {
    await AuthService.getProfile();
    await _fetchAttendanceData();
    await EventService.getEvents(forceRefresh: true);
  }

  void _openPhotoViewer(UserModel user) {
    if (user.photoUrl != null && user.photoUrl!.isNotEmpty) {
      PhotoViewerDialog.show(
        context,
        photoUrl: user.photoUrl!,
        userName: user.fullName,
        subtitle: user.role.displayName,
      );
    } else {
      widget.onNavigateToProfile?.call();
    }
  }

  void _handleGenerarQr(BuildContext context, UserModel user) {
    if (user.canManageAttendanceQr) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const QrDisplayScreen(mode: QrMode.attendance),
        ),
      );
    } else {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          icon: Container(
            padding: const EdgeInsets.all(12),
            decoration: const BoxDecoration(
              color: Color(0xFFFEF3C7),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.shield_outlined, color: Color(0xFFD97706), size: 36),
          ),
          title: const Text(
            'Acceso Restringido',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
          ),
          content: const Text(
            'La función Generar QR está reservada exclusivamente para el Administrador y los Supervisores autorizados para la toma de asistencia.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, height: 1.4),
          ),
          actions: [
            Center(
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF10B981),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Entendido', style: TextStyle(color: Colors.white)),
              ),
            ),
          ],
        ),
      );
    }
  }

  static Route<T> _fastRoute<T>(Widget page) {
    return PageRouteBuilder<T>(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 140),
      reverseTransitionDuration: const Duration(milliseconds: 100),
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, animation, __, child) {
        return FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOutQuad),
          child: child,
        );
      },
    );
  }

  void _openEventAdminQr(BuildContext context, {String? initialEventId}) {
    Navigator.of(context).push(
      _fastRoute(EventQrGeneratorScreen(initialEventId: initialEventId)),
    );
  }

  Future<void> _handleEscanearQr(BuildContext context) async {
    final res = await Navigator.of(context).push(
      _fastRoute(const QrScannerScreen(target: ScanTarget.attendance)),
    );
    if (res == true && mounted) {
      await _fetchAttendanceData();
      await EventService.getEvents();
    }
  }

  bool get _isAfternoonShift => DateTime.now().hour >= 13;

  String get _currentShiftTimeRange =>
      _isAfternoonShift ? '2:00 pm - 7:00 pm' : '8:00 am - 1:00 pm';

  String _getCurrentShiftLabel() {
    return _isAfternoonShift ? 'Turno Tarde' : 'Turno Mañana';
  }


  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        ThemeService.accentColorNotifier,
        WallpaperService.wallpaperNotifier,
      ]),
      builder: (context, _) {
        return ValueListenableBuilder<UserModel?>(
          valueListenable: StorageService.currentUserNotifier,
          builder: (context, rawUser, _) {
            final user = rawUser ?? StorageService.currentUser;
            if (user == null) {
              return const Center(child: CircularProgressIndicator(color: Color(0xFF10B981)));
            }

            AttendanceModel? entry;
            AttendanceModel? exit;

            for (final r in _todayRecords) {
              if (r.userId.toString() != user.id.toString()) continue;
              if (r.type == AttendanceType.CHECK_IN) {
                if (entry == null || r.timestamp.isBefore(entry.timestamp)) {
                  entry = r;
                }
              } else if (r.type == AttendanceType.CHECK_OUT) {
                if (exit == null || r.timestamp.isAfter(exit.timestamp)) {
                  exit = r;
                }
              }
            }

            final isSupervisor = user.isSupervisor;
            final isRegularUser = user.role == UserRole.USER;
            final pageBackground = WallpaperService.currentWallpaper.hasWallpaper
                ? Colors.transparent
                : ThemeService.scaffoldBg(context);

            return SafeArea(
              child: ColoredBox(
                color: isRegularUser ? pageBackground : Colors.transparent,
                child: RefreshIndicator(
                  color: ThemeService.primaryColor(context),
                  backgroundColor: _cardBg(context),
                  onRefresh: _refreshAll,
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.symmetric(
                      horizontal: isRegularUser ? 0 : user.role == UserRole.GESTOR_EVENTO ? 11 : 16,
                      vertical: isRegularUser ? 0 : 14,
                    ),
                    child: Responsive.constrained(
                      context,
                      maxTabletWidth: 680,
                      child: ValueListenableBuilder<List<EventModel>>(
                        valueListenable: EventService.eventsNotifier,
                        builder: (context, events, _) {
                          Widget dashboardContent;
                          if (user.role == UserRole.ADMIN_EVENTO) {
                            dashboardContent = EventAdminHome(
                              user: user,
                              events: events,
                              now: DateTime.now(),
                              onAvatarTap: () => _openPhotoViewer(user),
                              onSelectEvent: (eligible) => _openEventAdminQr(
                                context,
                                initialEventId: eligible.firstOrNull?.id,
                              ),
                            );
                          } else if (user.isAdmin) {
                            dashboardContent = _buildGeneralAdminDashboard(context, user);
                          } else if (user.role == UserRole.GESTOR_EVENTO) {
                            dashboardContent = EventManagerHome(
                              user: user, events: events, now: DateTime.now(),
                              onAvatar: () => _openPhotoViewer(user),
                              onTab: (index) => widget.onTab?.call(index),
                            );
                          } else if (isSupervisor) {
                            dashboardContent = _buildSupervisorDashboard(context, user, events);
                          } else {
                            dashboardContent = _buildUserDashboard(context, user, entry, exit);
                          }

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!isSupervisor &&
                                  !user.isAdmin &&
                                  !user.isGestorEvento)
                                _buildOfflineSyncBanner(context),
                              dashboardContent,
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _userOfficeLabel(UserModel user) {
    final location = user.officeLocation?.trim();
    if (location != null && location.isNotEmpty) return location;
    return 'Sin sede asignada';
  }

  // ===========================================================================
  // Dashboard del administrador general (Admin IIAP).
  // ===========================================================================

  Widget _buildGeneralAdminDashboard(
    BuildContext context,
    UserModel user,
  ) {
    final now = DateTime.now();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final surface = _cardBg(context);
    final border = _cardBorder(context);
    final ink = dark ? Colors.white : const Color(0xFF111827);
    final muted = dark ? const Color(0xFFD1D9E0) : const Color(0xFF334155);
    final officeLabel = _userOfficeLabel(user);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DashboardUserHeader(
          user: user,
          subtitle: user.role.displayName,
          onAvatarTap: () => _openPhotoViewer(user),
        ),
        const SizedBox(height: 14),
        _buildServerConnectionCard(context),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: surface,
            border: Border.all(color: border),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DashboardGreeting(role: user.role.displayName, now: now),
              const SizedBox(height: 12),
              Text(
                'Qué gusto verte hoy. Desde aquí puedes supervisar la asistencia institucional, emitir códigos QR y gestionar eventos y usuarios del IIAP.',
                style: TextStyle(color: muted, fontSize: 14, height: 1.45),
              ),
              const SizedBox(height: 14),
              Divider(height: 1, color: border),
              const SizedBox(height: 11),
              Row(
                children: [
                  Icon(Icons.apartment_rounded, size: 16, color: muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      officeLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Turno',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Tiempo completo',
                    style: TextStyle(
                      color: ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        DashboardQrCard(
          title: 'Generar QR de Evento',
          description: 'Selecciona un evento y comparte su código para registrar a los participantes.',
          icon: Icons.event_outlined,
          action: 'Seleccionar evento',
          onPressed: () => _openEventAdminQr(context),
        ),
        const SizedBox(height: 16),
        DashboardQrCard(
          title: 'Generar QR de Asistencia',
          description: 'Muestra el código del turno para registrar la entrada o salida del personal.',
          icon: Icons.access_time_rounded,
          action: 'Abrir QR de turno',
          onPressed: () => _handleGenerarQr(context, user),
        ),
        const SizedBox(height: 24),
      ],
    );
  }


  // ===========================================================================
  // 2. DASHBOARD DEL SUPERVISOR (TURNO ROTATIVO MAÑANA / TARDE)
  // ===========================================================================

  Widget _buildSupervisorDashboard(
    BuildContext context,
    UserModel user,
    List<EventModel> events,
  ) {
    final today = DateTime.now();
    const weekdays = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];
    const months = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
    final dateLabel = '${weekdays[today.weekday - 1][0].toUpperCase()}${weekdays[today.weekday - 1].substring(1)}, ${today.day} de ${months[today.month - 1]}';
    AttendanceModel? entry;
    AttendanceModel? exit;
    for (final record in _todayRecords) {
      if (record.userId.toString() != user.id.toString()) continue;
      if (record.type == AttendanceType.CHECK_IN &&
          (entry == null || record.timestamp.isBefore(entry.timestamp))) {
        entry = record;
      } else if (record.type == AttendanceType.CHECK_OUT &&
          (exit == null || record.timestamp.isAfter(exit.timestamp))) {
        exit = record;
      }
    }
    final surface = _cardBg(context);
    final border = _cardBorder(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? Colors.white : const Color(0xFF111827);
    final muted = dark ? const Color(0xFFD1D9E0) : const Color(0xFF334155);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DashboardUserHeader(user: user, onAvatarTap: () => _openPhotoViewer(user)),
        const SizedBox(height: 14),
        _buildServerConnectionCard(context),
        const SizedBox(height: 20),
        _buildSupervisorWelcomeCard(
          context, user, dateLabel, _currentShiftTimeRange, ink, muted, surface, border,
        ),
        const SizedBox(height: 20),
        _buildSupervisorAttendanceActions(context, user),
        const SizedBox(height: 18),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 9),
          child: Row(children: [
            Expanded(
              child: Text(
                'Registros de hoy',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: ink, fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                entry == null && exit == null ? 'Sin registros aún' : 'Tu asistencia',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: muted, fontSize: 12),
              ),
            ),
          ]),
        ),
        Row(children: [
          Expanded(child: _buildCompactAttendanceRecord('Entrada', _formatRecordTime(entry), Icons.login_rounded, border, muted, surface)),
          const SizedBox(width: 14),
          Expanded(child: _buildCompactAttendanceRecord('Salida', _formatRecordTime(exit), Icons.logout_rounded, border, muted, surface)),
        ]),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _buildServerConnectionCard(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = ThemeService.primaryColor(context);
    final now = DateTime.now();
    final time = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    return ValueListenableBuilder<bool>(
      valueListenable: ConnectivityService.isOnlineNotifier,
      builder: (context, online, _) => ValueListenableBuilder<int>(
        valueListenable: OfflineSyncService.pendingCountNotifier,
        builder: (context, pending, _) => ValueListenableBuilder<bool>(
          valueListenable: OfflineSyncService.isSyncingNotifier,
          builder: (context, syncing, _) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
            decoration: BoxDecoration(
              color: ThemeService.containerColor(context)
                  .withValues(alpha: dark ? 0.55 : 0.62),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(children: [
              Icon(
                online ? Icons.cloud_done_outlined : Icons.cloud_off_rounded,
                size: 18,
                color: online ? accent : const Color(0xFFC2413A),
              ),
              const SizedBox(width: 9),
              Expanded(child: Text(
                !online
                    ? 'Sin conexión ·\nSincronización pendiente'
                    : syncing
                        ? 'Conectado al servidor ·\nSincronizando registros'
                        : pending > 0
                            ? 'Conectado al servidor ·\n$pending registro${pending == 1 ? '' : 's'} pendiente${pending == 1 ? '' : 's'}'
                            : 'Conectado al servidor ·\nSincronización activa',
                style: TextStyle(color: dark ? const Color(0xFFD6E0E1) : const Color(0xFF334155), fontSize: 12, height: 1.2),
              )),
              const SizedBox(width: 8),
              Text(time, style: TextStyle(color: dark ? Colors.white : const Color(0xFF0F172A), fontSize: 12, fontFeatures: const [FontFeature.tabularFigures()])),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _buildSupervisorWelcomeCard(BuildContext context, UserModel user, String dateLabel, String schedule, Color ink, Color muted, Color surface, Color border) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final location = _userOfficeLabel(user);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: surface, border: Border.all(color: border), borderRadius: BorderRadius.circular(22)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(dateLabel, style: TextStyle(color: muted, fontSize: 12)),
            const SizedBox(height: 6),
            Text(
              switch (user.gender?.toUpperCase()) {
                'FEMENINO' => '¡Hola, Supervisora!',
                'MASCULINO' => '¡Hola, Supervisor!',
                _ => '¡Hola!',
              },
              style: TextStyle(color: ink, fontSize: 24, height: 1.12, fontWeight: FontWeight.w800),
            ),
          ])),
          Container(width: 40, height: 40, decoration: BoxDecoration(color: dark ? const Color(0xFF263639) : const Color(0xFFE4ECEB), shape: BoxShape.circle), child: Icon(Icons.waving_hand_rounded, color: const Color(0xFF0E7775), size: 23)),
        ]),
        const SizedBox(height: 12),
        Text('Qué gusto verte hoy. Estás a cargo del registro de asistencia laboral; no olvides marcar también la tuya.', style: TextStyle(color: muted, fontSize: 14, height: 1.45)),
        const SizedBox(height: 14),
        Divider(height: 1, color: border),
        const SizedBox(height: 11),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Icon(Icons.apartment_rounded, size: 16, color: muted), const SizedBox(width: 6), Expanded(child: Text(location, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: muted, fontSize: 12)))]),
          const SizedBox(height: 8),
          Row(children: [Expanded(child: Text(_getCurrentShiftLabel(), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: muted, fontSize: 12))), const SizedBox(width: 8), Text(schedule, style: TextStyle(color: ink, fontSize: 11, fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()]))]),
        ]),
      ]),
    );
  }

  Widget _buildSupervisorAttendanceActions(BuildContext context, UserModel user) {
    const teal = Color(0xFF0E6868);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
          decoration: BoxDecoration(color: teal, borderRadius: BorderRadius.circular(24)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Expanded(child: Text('Control de\nasistencia', style: TextStyle(color: Colors.white, fontSize: 23, height: 1.18, fontWeight: FontWeight.w800))),
              Container(width: 48, height: 48, decoration: const BoxDecoration(color: Color(0xFF07595B), shape: BoxShape.circle), child: const Icon(Icons.qr_code_2_rounded, color: Colors.white, size: 26)),
            ]),
            const SizedBox(height: 7),
            Text('Genera el código QR del ${_getCurrentShiftLabel().toLowerCase()} para tu equipo o escanea un código para marcar tu propia asistencia.', style: const TextStyle(color: Color(0xFFC6F5F1), fontSize: 13.5, height: 1.4)),
            const SizedBox(height: 17),
            SizedBox(width: double.infinity, height: 52, child: ElevatedButton.icon(
              onPressed: () => _handleGenerarQr(context, user),
              icon: const Icon(Icons.qr_code_2_rounded, size: 18),
              label: const Text('Generar QR de turno', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF07595B), elevation: 0, shape: const StadiumBorder()),
            )),
            const SizedBox(height: 8),
            SizedBox(width: double.infinity, height: 52, child: OutlinedButton.icon(
              onPressed: () => _handleEscanearQr(context),
              icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
              label: const Text('Escanear QR', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Color(0xFF4A9998)), backgroundColor: const Color(0xFF07595B), shape: const StadiumBorder()),
            )),
          ]),
        ),
      ],
    );
  }

  String _formatRecordTime(AttendanceModel? record) {
    if (record == null) return '--:--';
    return '${record.timestamp.hour.toString().padLeft(2, '0')}:${record.timestamp.minute.toString().padLeft(2, '0')}';
  }

  // ===========================================================================
  // 3. DASHBOARD DEL USUARIO / EMPLEADO REGULAR
  // ===========================================================================

  Widget _buildUserDashboard(
    BuildContext context,
    UserModel user,
    AttendanceModel? entry,
    AttendanceModel? exit,
  ) {
    final schedule = ScheduleService.getSchedule(user.id, user: user);
    final now = DateTime.now();
    const weekdays = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];
    const months = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
    final dateLabel = '${weekdays[now.weekday - 1][0].toUpperCase()}${weekdays[now.weekday - 1].substring(1)}, ${now.day} de ${months[now.month - 1]}';
    final nameParts = user.fullName.trim().split(RegExp(r'\s+')).where((part) => part.isNotEmpty).toList();
    final firstName = nameParts.isEmpty ? 'Usuario' : nameParts.first;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : const Color(0xFF111827);
    final inkColor = isDark ? const Color(0xFFD1D9E0) : const Color(0xFF334155);
    final mutedColor = isDark ? const Color(0xFF9BAAB5) : const Color(0xFF64748B);
    final accent = ThemeService.primaryColor(context);
    final accentForeground = accent.computeLuminance() > 0.48
        ? const Color(0xFF102027)
        : Colors.white;
    final surface = _cardBg(context);
    final border = ThemeService.cardBorder(context);
    String time(AttendanceModel? record) => record == null
        ? '--:--'
        : '${record.timestamp.hour.toString().padLeft(2, '0')}:${record.timestamp.minute.toString().padLeft(2, '0')}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
          decoration: BoxDecoration(color: surface, border: Border(bottom: BorderSide(color: border))),
          child: Row(children: [
            InkWell(
              onTap: () => _openPhotoViewer(user),
              borderRadius: BorderRadius.circular(22),
              child: AppCachedAvatar(
                imageUrl: user.photoUrl,
                name: user.fullName,
                size: 44,
                backgroundColor: accent,
              ),
            ),
            const SizedBox(width: 9),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 20),
                child: Text(
                  user.fullName,
                  style: TextStyle(
                    color: titleColor,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(user.office.isNotEmpty ? user.office : (user.position?.isNotEmpty == true ? user.position! : 'Colaborador'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: mutedColor, fontSize: 12)),
            ])),
            ValueListenableBuilder<bool>(valueListenable: ConnectivityService.isOnlineNotifier, builder: (context, online, _) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
              decoration: BoxDecoration(color: online ? const Color(0xFFD2F3E2) : const Color(0xFFFCE2E2), borderRadius: BorderRadius.circular(20)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.circle, size: 8, color: online ? const Color(0xFF18794E) : Colors.red), const SizedBox(width: 5), Text(online ? 'En línea' : 'Sin conexión', style: TextStyle(color: online ? const Color(0xFF155D42) : Colors.red.shade800, fontSize: 12))]),
            )),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: _buildServerConnectionCard(context),
            ),
            Container(
              padding: const EdgeInsets.all(20), margin: const EdgeInsets.only(bottom: 20),
              decoration: BoxDecoration(color: surface, border: Border.all(color: border), borderRadius: BorderRadius.circular(20)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(dateLabel, style: TextStyle(color: mutedColor, fontSize: 12)), const SizedBox(height: 5), SizedBox(height: 34, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('¡Hola, $firstName!', style: TextStyle(color: titleColor, fontSize: 27, fontWeight: FontWeight.w800, height: 1.1))))])), const SizedBox(width: 8), Container(width: 40, height: 40, decoration: BoxDecoration(color: ThemeService.containerColor(context), borderRadius: BorderRadius.circular(15)), child: Icon(Icons.waving_hand_rounded, color: accent, size: 24))]),
                const SizedBox(height: 16),
                Text(entry == null ? 'Qué gusto verte hoy. Tu turno está programado de ${schedule.checkInTimeFormatted} a ${schedule.checkOutTimeFormatted} y aún no registras tu entrada.' : exit == null ? 'Tu entrada quedó registrada a las ${time(entry)}. Recuerda registrar tu salida al finalizar tu jornada.' : 'Tu jornada de hoy quedó registrada. ¡Que tengas un buen día!', style: TextStyle(color: inkColor, fontSize: 14, height: 1.45)),
                const SizedBox(height: 15), Divider(height: 1, color: border), const SizedBox(height: 10),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children: [Icon(Icons.apartment_rounded, size: 16, color: inkColor), const SizedBox(width: 6), Expanded(child: Text(_userOfficeLabel(user), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: inkColor, fontSize: 12)))]), const SizedBox(height: 8), Row(children: [Expanded(child: Text(_isAfternoonShift ? 'Turno Tarde' : 'Turno Mañana', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: inkColor, fontSize: 12))), const SizedBox(width: 8), Text(_currentShiftTimeRange, style: TextStyle(color: titleColor, fontSize: 12, fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()]))])]),
              ]),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(24, 23, 24, 24), margin: const EdgeInsets.only(bottom: 20),
              decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(24)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: Text('Escanea tu\nasistencia', style: TextStyle(color: accentForeground, fontSize: 24, height: 1.2, fontWeight: FontWeight.w800))), Container(width: 48, height: 48, decoration: BoxDecoration(color: accentForeground.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(18)), child: Icon(Icons.qr_code_2_rounded, size: 27, color: accentForeground))]),
                const SizedBox(height: 7), Text('Apunta la cámara al código QR del punto de acceso para registrar tu entrada o salida al instante.', style: TextStyle(color: accentForeground.withValues(alpha: 0.78), fontSize: 14, height: 1.4)),
                const SizedBox(height: 19), SizedBox(width: double.infinity, height: 52, child: ElevatedButton.icon(onPressed: () => _handleEscanearQr(context), icon: Icon(Icons.qr_code_scanner_rounded, color: accent, size: 19), label: Text('Escanear código QR', style: TextStyle(color: accent, fontSize: 14, fontWeight: FontWeight.w700)), style: ElevatedButton.styleFrom(backgroundColor: surface, foregroundColor: accent, elevation: 0, shape: const StadiumBorder()))),
              ]),
            ),
            Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 9), child: Row(children: [Expanded(child: Text('Registros de hoy', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: titleColor, fontSize: 15, fontWeight: FontWeight.w700))), const SizedBox(width: 8), Flexible(child: Text(entry == null && exit == null ? 'Sin registros aún' : 'Actualizado', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: mutedColor, fontSize: 12)))])),
            Row(children: [Expanded(child: _buildCompactAttendanceRecord('Entrada', time(entry), Icons.login_rounded, border, inkColor, surface)), const SizedBox(width: 14), Expanded(child: _buildCompactAttendanceRecord('Salida', time(exit), Icons.logout_rounded, border, inkColor, surface))]),
          ]),
        ),
      ],
    );
  }

  Widget _buildCompactAttendanceRecord(String label, String value, IconData icon, Color border, Color ink, Color surface) {
    return Container(height: 86, padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13), decoration: BoxDecoration(color: surface, border: Border.all(color: border), borderRadius: BorderRadius.circular(20)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children: [Expanded(child: Text(label, style: TextStyle(color: ink, fontSize: 12))), Icon(icon, color: ink, size: 16)]), const Spacer(), Text(value, style: TextStyle(color: ink, fontSize: 23, fontWeight: FontWeight.w700, letterSpacing: 1, fontFeatures: const [FontFeature.tabularFigures()]))]));
  }

  Color _cardBg(BuildContext context) {
    final hasWallpaper = WallpaperService.currentWallpaper.hasWallpaper;
    return hasWallpaper
        ? ThemeService.cardBg(context).withValues(alpha: 0.82)
        : ThemeService.cardBg(context);
  }

  Color _cardBorder(BuildContext context) {
    return ThemeService.cardBorder(context);
  }

  Widget _buildOfflineSyncBanner(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        ConnectivityService.isOnlineNotifier,
        OfflineSyncService.pendingCountNotifier,
        OfflineSyncService.isSyncingNotifier,
      ]),
      builder: (context, _) {
        final pendingCount = OfflineSyncService.pendingCountNotifier.value;
        final isOnline = ConnectivityService.isOnline;
        final isSyncing = OfflineSyncService.isSyncingNotifier.value;
        final isDark = Theme.of(context).brightness == Brightness.dark;

        if (pendingCount == 0 && isOnline) {
          return const SizedBox.shrink();
        }

        if (pendingCount > 0) {
          return Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: isDark
                    ? [const Color(0xFF451A03), const Color(0xFF291002)]
                    : [const Color(0xFFFEF3C7), const Color(0xFFFDE68A)],
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isDark ? const Color(0xFFD97706).withValues(alpha: 0.5) : const Color(0xFFF59E0B),
                width: 1,
              ),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.cloud_upload_rounded,
                  color: Color(0xFFD97706),
                  size: 18,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    pendingCount == 1
                        ? '1 marcaje guardado offline (se enviará automáticamente al reconectar)'
                        : '$pendingCount marcajes offline (se enviarán automáticamente al reconectar)',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white : const Color(0xFF78350F),
                    ),
                  ),
                ),
                if (isSyncing) ...[
                  const SizedBox(width: 8),
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFFD97706),
                    ),
                  ),
                ],
              ],
            ),
          );
        }

        return const SizedBox.shrink();
      },
    );
  }
}
