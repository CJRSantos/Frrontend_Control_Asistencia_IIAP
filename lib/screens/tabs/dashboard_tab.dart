import '../../widgets/event_image_widget.dart';
import 'dart:async';
import 'dart:ui' show FontFeature, ImageFilter;
import 'package:flutter/material.dart';

import '../../models/attendance_model.dart';
import '../../models/event_model.dart';
import '../../models/user_model.dart';
import '../../services/attendance_service.dart';
import '../../services/auth_service.dart';
import '../../services/connectivity_service.dart';
import '../../services/event_service.dart';
import '../../services/notification_service.dart';
import '../../services/storage_service.dart';
import '../../services/theme_service.dart';
import '../../services/wallpaper_service.dart';
import '../../services/offline_sync_service.dart';
import '../../services/schedule_service.dart';
import '../../utils/responsive.dart';
import '../events/create_event_screen.dart';
import '../events/event_detail_screen.dart';
import '../events/event_qr_display_screen.dart';
import '../events/events_list_screen.dart';
import '../qr/qr_display_screen.dart';
import '../qr/qr_scanner_screen.dart';
import '../notifications_settings_screen.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/app_cached_avatar.dart';
import '../../widgets/photo_viewer_dialog.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'dart:convert';

class DashboardTab extends StatefulWidget {
  final VoidCallback? onNavigateToHistory;
  final VoidCallback? onNavigateToProfile;
  final VoidCallback? onNavigateToEvents;
  final VoidCallback? onNavigateToStaff;

  const DashboardTab({
    super.key,
    this.onNavigateToHistory,
    this.onNavigateToProfile,
    this.onNavigateToEvents,
    this.onNavigateToStaff,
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
    final cachedToday = AttendanceService.getCachedTodayRecords();
    if (mounted && cachedToday.isNotEmpty) {
      setState(() {
        _todayRecords = cachedToday;
      });
    }

    _fetchAttendanceData();
    EventService.getEvents();
  }

  bool _areRecordsDifferent(List<AttendanceModel> oldList, List<AttendanceModel> newList) {
    if (oldList.length != newList.length) return true;
    if (oldList.isEmpty) return false;
    return oldList.first.id != newList.first.id || oldList.last.id != newList.last.id;
  }

  Future<void> _fetchAttendanceData() async {
    if (!mounted) return;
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
    await EventService.getEvents();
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

  Future<void> _handleGenerarQrEvento(BuildContext context, EventModel? featuredEvent) async {
    if (featuredEvent != null) {
      Navigator.of(context).push(
        _fastRoute(EventQrDisplayScreen(event: featuredEvent)),
      );
      return;
    }

    var events = EventService.eventsNotifier.value;
    if (events.isEmpty) {
      events = await EventService.getEvents();
    }

    if (!context.mounted) return;

    if (events.length == 1) {
      Navigator.of(context).push(
        _fastRoute(EventQrDisplayScreen(event: events.first)),
      );
    } else if (events.length > 1) {
      _showEventSelectionModal(context, events);
    } else {
      _showNoEventsQrModal(context);
    }
  }

  void _showNoEventsQrModal(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = ThemeService.primaryColor(context);

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0C1316) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(
              color: isDark ? const Color(0xFF1B2E36) : const Color(0xFFE2E8F0),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 25,
                offset: const Offset(0, -6),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 28),
          child: SafeArea(
            child: Responsive.constrained(
              ctx,
              maxTabletWidth: 550,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 44,
                      height: 4.5,
                      decoration: BoxDecoration(
                        color: Colors.grey.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F2D24),
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFF176044), width: 1.5),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF10B981).withValues(alpha: 0.25),
                            blurRadius: 16,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.qr_code_2_rounded,
                        color: Color(0xFF10B981),
                        size: 42,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'GENERAR QR DE EVENTOS',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.2,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Para proyectar un código QR de evento con rotación dinámica, primero debes programar o seleccionar un evento para tu Unidad Organizativa.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.45,
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 22),
                  SizedBox(
                    height: 50,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primary,
                        foregroundColor: const Color(0xFF091417),
                        elevation: 3,
                        shadowColor: primary.withValues(alpha: 0.4),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () async {
                        Navigator.of(ctx).pop();
                        final created = await Navigator.of(context).push(
                          _fastRoute(const CreateEventScreen()),
                        );
                        if (created == true && context.mounted) {
                          final evs = await EventService.getEvents(forceRefresh: true);
                          if (evs.isNotEmpty && context.mounted) {
                            Navigator.of(context).push(
                              _fastRoute(EventQrDisplayScreen(event: evs.first)),
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
                      label: const Text(
                        'Crear Nuevo Evento Ahora',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 48,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(
                          color: isDark ? const Color(0xFF1E3A8A) : const Color(0xFF3B82F6),
                          width: 1.2,
                        ),
                        backgroundColor: isDark
                            ? const Color(0xFF0F1E36)
                            : const Color(0xFFEFF6FF),
                        foregroundColor: const Color(0xFF60A5FA),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const QrDisplayScreen(mode: QrMode.attendance),
                          ),
                        );
                      },
                      icon: const Icon(Icons.screen_share_rounded, size: 18),
                      label: const Text(
                        'Emitir QR Kiosko de Asistencia UO',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const EventsListScreen()),
                      );
                    },
                    icon: const Icon(Icons.calendar_month_rounded, size: 17),
                    label: const Text(
                      'Ver Lista y Agenda de Eventos',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _showEventSelectionModal(BuildContext context, List<EventModel> events) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = ThemeService.primaryColor(context);

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.78,
          ),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0C1316) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(
              color: isDark ? const Color(0xFF1B2E36) : const Color(0xFFE2E8F0),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 25,
                offset: const Offset(0, -6),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: SafeArea(
            child: Responsive.constrained(
              ctx,
              maxTabletWidth: 600,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 44,
                      height: 4.5,
                      decoration: BoxDecoration(
                        color: Colors.grey.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(7),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0F2D24),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.qr_code_2_rounded,
                              color: Color(0xFF10B981),
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            'SELECCIONA EL EVENTO',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.1,
                              color: isDark ? Colors.white : const Color(0xFF0F172A),
                            ),
                          ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F3224),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFF176044)),
                        ),
                        child: Text(
                          '${events.length} EVENTOS',
                          style: const TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF10B981),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Toca un evento para proyectar su código QR rotativo en pantalla.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: events.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (itemCtx, index) {
                        final evt = events[index];
                        final isNow = evt.isActiveNow;

                        return Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: () {
                              Navigator.of(ctx).pop();
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => EventQrDisplayScreen(event: evt),
                                ),
                              );
                            },
                            borderRadius: BorderRadius.circular(16),
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: isNow
                                    ? (isDark ? const Color(0xFF0E251E) : const Color(0xFFECFDF5))
                                    : (isDark ? const Color(0xFF131D22) : const Color(0xFFF8FAFC)),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: isNow
                                      ? const Color(0xFF10B981)
                                      : (isDark ? const Color(0xFF223640) : const Color(0xFFE2E8F0)),
                                  width: isNow ? 1.6 : 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      color: isNow
                                          ? const Color(0xFF10B981).withValues(alpha: 0.2)
                                          : (isDark ? const Color(0xFF1C2A30) : const Color(0xFFE2E8F0)),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Icon(
                                      Icons.qr_code_rounded,
                                      color: isNow ? const Color(0xFF10B981) : const Color(0xFF94A3B8),
                                      size: 24,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: [
                                            if (isNow)
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF10B981),
                                                  borderRadius: BorderRadius.circular(4),
                                                ),
                                                child: const Text(
                                                  'EN CURSO',
                                                  style: TextStyle(
                                                    fontSize: 8.5,
                                                    fontWeight: FontWeight.bold,
                                                    color: Color(0xFF091417),
                                                  ),
                                                ),
                                              ),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF162B24),
                                                borderRadius: BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                evt.displayTypeName.toUpperCase(),
                                                style: const TextStyle(
                                                  fontSize: 8.5,
                                                  fontWeight: FontWeight.bold,
                                                  color: Color(0xFF34D399),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          evt.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.bold,
                                            color: isDark ? Colors.white : const Color(0xFF0F172A),
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${evt.location} • ${evt.attendeesCount} inscritos',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Icon(
                                    Icons.arrow_forward_ios_rounded,
                                    size: 15,
                                    color: isNow ? const Color(0xFF10B981) : const Color(0xFF64748B),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 46,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: primary.withValues(alpha: 0.5)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () async {
                        Navigator.of(ctx).pop();
                        final created = await Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const CreateEventScreen()),
                        );
                        if (created == true && context.mounted) {
                          await EventService.getEvents(forceRefresh: true);
                        }
                      },
                      icon: Icon(Icons.add_rounded, color: primary, size: 18),
                      label: Text(
                        'Crear Nuevo Evento',
                        style: TextStyle(
                          color: primary,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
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

  String _formatTime(DateTime dt) {
    final hour = dt.hour;
    final minute = dt.minute;
    final period = hour >= 12 ? 'PM' : 'AM';
    final displayHour = hour == 0 ? 12 : (hour > 12 ? hour - 12 : hour);
    final hourStr = displayHour.toString().padLeft(2, '0');
    final minStr = minute.toString().padLeft(2, '0');
    return '$hourStr:$minStr $period';
  }

  bool get _isAfternoonShift => DateTime.now().hour >= 13;

  String get _currentShiftTimeRange =>
      _isAfternoonShift ? '2:00 pm - 7:00 pm' : '8:00 am - 1:00 pm';

  String _getCurrentShiftLabel() {
    return _isAfternoonShift ? 'Turno Tarde' : 'Turno Mañana';
  }

  String _getMonthAbbr(int month) {
    const months = ['Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun', 'Jul', 'Ago', 'Set', 'Oct', 'Nov', 'Dic'];
    if (month >= 1 && month <= 12) return months[month - 1];
    return '';
  }

  String _formatGestorEventTimeShort(EventModel event) {
    final now = DateTime.now();
    final isToday = event.startDate.year == now.year &&
        event.startDate.month == now.month &&
        event.startDate.day == now.day;

    final prefix = isToday ? 'Hoy' : '${event.startDate.day} ${_getMonthAbbr(event.startDate.month)}';
    final startStr = _formatTime(event.startDate);
    return '$prefix • $startStr';
  }

  String _getInitials(String name) {
    if (name.trim().isEmpty) return 'U';
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return parts[0].substring(0, parts[0].length >= 2 ? 2 : 1).toUpperCase();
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

            // Determinación de la vista según el rol exacto:
            // 1. Gestor de Eventos o Admin de Evento/UO -> Vista Gestor de Eventos / UO
            // 2. Supervisor -> Vista de Supervisión Cuadrilla
            // 3. Admin General -> Acceso a herramientas de gestión
            // 4. Usuario Común -> Vista de empleado personal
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
                      horizontal: isRegularUser ? 0 : 16,
                      vertical: isRegularUser ? 0 : 14,
                    ),
                    child: Responsive.constrained(
                      context,
                      maxTabletWidth: 680,
                      child: ValueListenableBuilder<List<EventModel>>(
                        valueListenable: EventService.eventsNotifier,
                        builder: (context, events, _) {
                          Widget dashboardContent;
                          if (user.role == UserRole.ADMIN_EVENTO || user.isAdmin) {
                            dashboardContent = _buildAdminEventoDashboard(context, user, events);
                          } else if (user.role == UserRole.GESTOR_EVENTO) {
                            dashboardContent = _buildGestorEventoDashboard(context, user, events);
                          } else if (isSupervisor) {
                            dashboardContent = _buildSupervisorDashboard(context, user, events);
                          } else {
                            dashboardContent = _buildUserDashboard(context, user, entry, exit);
                          }

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!isSupervisor) _buildOfflineSyncBanner(context),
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

  // ===========================================================================
  // 1. DASHBOARD DEL ADMIN EVENTO / UO
  // ===========================================================================

  Widget _buildAdminEventoDashboard(
    BuildContext context,
    UserModel user,
    List<EventModel> events,
  ) {
    final now = DateTime.now();

    final activeOrUpcoming = events
        .where((e) => e.endDate.isAfter(now) || e.isActiveNow)
        .toList();
    final featuredEvent = activeOrUpcoming.isNotEmpty
        ? activeOrUpcoming.first
        : (events.isNotEmpty ? events.first : null);

    final nameParts = user.fullName.trim().split(RegExp(r'\s+'));
    final firstName = nameParts.isNotEmpty ? nameParts.first : 'Jordan';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildGestorHeader(context, user),

        const SizedBox(height: 18),

        _buildPremiumCard(
          context: context,
          borderRadius: 24,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
          child: Row(
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: -10,
                    top: -10,
                    child: Container(
                      width: 78,
                      height: 78,
                      decoration: const BoxDecoration(
                        gradient: RadialGradient(
                          colors: [Color(0x1710B981), Color(0x0010B981)],
                        ),
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: () => _openPhotoViewer(user),
                    borderRadius: BorderRadius.circular(18),
                    child: AppCachedAvatar(
                      imageUrl: user.photoUrl,
                      name: user.fullName,
                      size: 58,
                      borderRadius: BorderRadius.circular(18),
                      backgroundColor: const Color(0xFF2563EB),
                    ),
                  ),
                  Positioned(
                    bottom: -2,
                    right: -2,
                    child: Container(
                      width: 15,
                      height: 15,
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _cardBg(context),
                          width: 2.5,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      user.role == UserRole.ADMIN_EVENTO ? 'ADMIN EVENTO / UO' : 'GESTOR EVENTO / UO',
                      style: const TextStyle(
                        color: Color(0xFF34D399),
                        fontSize: 9.5,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Hola, $firstName',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.2,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 22),

        const Text(
          'Control de Asistencia',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w900,
            color: Colors.white,
            letterSpacing: 0.2,
          ),
        ),

        const SizedBox(height: 14),

        _buildStyledActionCard(
          context: context,
          icon: Icons.qr_code_2_rounded,
          accentColor: const Color(0xFF10B981),
          title: 'Generar QR de Evento',
          subtitle: 'Crea el QR para que los participantes registren su asistencia.',
          onTap: () => _handleGenerarQrEvento(context, featuredEvent),
        ),
        const SizedBox(height: 12),
        _buildStyledActionCard(
          context: context,
          icon: Icons.qr_code_scanner_rounded,
          accentColor: const Color(0xFF06B6D4),
          title: 'Escanear QR Asistente',
          subtitle: 'Escanea el QR del asistente para validar su ingreso al evento.',
          onTap: () => _handleEscanearQr(context),
        ),

        const SizedBox(height: 24),
      ],
    );
  }

  // ===========================================================================
  // 1. DASHBOARD DEL GESTOR DE EVENTOS / UO
  // ===========================================================================

  Widget _buildGestorEventoDashboard(
    BuildContext context,
    UserModel user,
    List<EventModel> events,
  ) {
    final now = DateTime.now();

    final activeOrUpcoming = events
        .where((e) => e.endDate.isAfter(now) || e.isActiveNow)
        .toList();
    final featuredEvent = activeOrUpcoming.isNotEmpty
        ? activeOrUpcoming.first
        : (events.isNotEmpty ? events.first : null);

    final nameParts = user.fullName.trim().split(RegExp(r'\s+'));
    final firstName = nameParts.isNotEmpty ? nameParts.first : 'Jordan';

    const uoTitle = 'IIAP, Sede Central, Iquitos';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildGestorHeader(context, user),

        const SizedBox(height: 18),

        _buildPremiumCard(
          context: context,
          borderRadius: 22,
          padding: const EdgeInsets.all(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.3),
              blurRadius: 14,
              offset: const Offset(0, 5),
            ),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  InkWell(
                    onTap: () => _openPhotoViewer(user),
                    borderRadius: BorderRadius.circular(16),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          left: -10,
                          top: -10,
                          child: Container(
                            width: 76,
                            height: 76,
                            decoration: const BoxDecoration(
                              gradient: RadialGradient(
                                colors: [Color(0x1710B981), Color(0x0010B981)],
                              ),
                            ),
                          ),
                        ),
                        Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            color: const Color(0xFF0D2520),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFF176044), width: 1.2),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(15),
                            child: AppCachedAvatar(
                              imageUrl: user.photoUrl,
                              name: user.fullName,
                              size: 56,
                              borderRadius: BorderRadius.circular(15),
                            ),
                          ),
                        ),
                        Positioned(
                          bottom: -2,
                          right: -2,
                          child: Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981),
                              shape: BoxShape.circle,
                              border: Border.all(color: _cardBg(context), width: 2),
                            ),
                            child: const Center(
                              child: Icon(Icons.check, size: 9, color: Colors.black),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Hola, $firstName',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            Flexible(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0C2621),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: const Color(0xFF0D5E4D)),
                                ),
                                child: Text(
                                  user.role == UserRole.ADMIN_EVENTO ? 'ADMIN EVENTO / UO' : 'GESTOR EVENTO / UO',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: Color(0xFF34D399)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(Icons.circle, color: Color(0xFF10B981), size: 6),
                            const SizedBox(width: 4),
                            const Text(
                              'Sincronizado',
                              style: TextStyle(fontSize: 9, fontWeight: FontWeight.w600, color: Color(0xFF34D399)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          uoTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF9CA3AF),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 22),

        const Text(
          'Control de Asistencia',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w900,
            color: Colors.white,
            letterSpacing: 0.2,
          ),
        ),

        const SizedBox(height: 12),

        _buildStyledActionCard(
          context: context,
          icon: Icons.qr_code_2_rounded,
          accentColor: const Color(0xFF10B981),
          title: 'Generar QR de Evento',
          subtitle: 'Proyecta el código QR oficial del evento.',
          onTap: () => _handleGenerarQrEvento(context, featuredEvent),
        ),
        const SizedBox(height: 12),
        _buildStyledActionCard(
          context: context,
          icon: Icons.camera_alt_rounded,
          accentColor: const Color(0xFF06B6D4),
          title: 'Escanear QR de Asistencia',
          subtitle: 'Escanea los QR de los participantes.',
          onTap: () => _handleEscanearQr(context),
        ),

        const SizedBox(height: 22),

        Row(
          children: [
            const Flexible(
              child: Text(
                'Eventos Asignados',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                  letterSpacing: 0.2,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
              decoration: BoxDecoration(
                color: const Color(0xFF18262B),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF263C45)),
              ),
              child: Text(
                '${events.length} en agenda',
                style: const TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFCBD5E1),
                ),
              ),
            ),
            const Spacer(),
            TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
              ),
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const EventsListScreen()),
                );
              },
              child: const Text(
                'Ver Todos',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF10B981),
                ),
              ),
            ),
          ],
        ),

        const SizedBox(height: 10),

        if (featuredEvent != null) ...[
          InkWell(
            onTap: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => EventDetailScreen(event: featuredEvent),
                ),
              );
              if (mounted) {
                await EventService.getEvents(forceRefresh: true);
              }
            },
            borderRadius: BorderRadius.circular(20),
            child: Container(
              decoration: BoxDecoration(
                color: _cardBg(context),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: _cardBorder(context), width: 1.2),
              ),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: 5,
                      decoration: const BoxDecoration(
                        color: Color(0xFF34D399),
                        borderRadius: BorderRadius.horizontal(left: Radius.circular(20)),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (featuredEvent.imageUrl != null && featuredEvent.imageUrl!.trim().isNotEmpty) ...[
                              GestureDetector(
                                onTap: () => EventImageWidget.showFullScreen(
                                  context,
                                  featuredEvent.imageUrl,
                                  title: featuredEvent.title,
                                ),
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  child: Container(
                                    height: 125,
                                    width: double.infinity,
                                    margin: const EdgeInsets.only(bottom: 12),
                                    child: EventImageWidget(
                                      imageUrl: featuredEvent.imageUrl,
                                      height: 125,
                                      width: double.infinity,
                                      fit: BoxFit.cover,
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF0E382E),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: const Color(0xFF165942)),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.groups_rounded, size: 11, color: Color(0xFF10B981)),
                                          SizedBox(width: 4),
                                          Text(
                                            'REUNIÓN UO',
                                            style: TextStyle(
                                              fontSize: 9,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF10B981),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: featuredEvent.isActiveNow
                                            ? const Color(0xFF0F3224)
                                            : const Color(0xFF0E2922),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: const Color(0xFF135A40)),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.circle,
                                            size: 5.5,
                                            color: featuredEvent.isActiveNow
                                                ? const Color(0xFF10B981)
                                                : const Color(0xFF34D399),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            featuredEvent.isActiveNow ? 'En curso' : 'Próximo',
                                            style: const TextStyle(
                                              fontSize: 9,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF34D399),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  _formatGestorEventTimeShort(featuredEvent),
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFFCBD5E1),
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 12),

                            Text(
                              featuredEvent.title,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                                height: 1.25,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),

                            const SizedBox(height: 8),

                            Row(
                              children: [
                                const Icon(Icons.location_on_outlined, color: Color(0xFF10B981), size: 14),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    featuredEvent.location,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: Color(0xFFCBD5E1),
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 14),

                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    _buildAttendeeAvatars(featuredEvent.attendees),
                                    const SizedBox(width: 8),
                                    Text(
                                      '${featuredEvent.attendees.length} registrados',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFFCBD5E1),
                                      ),
                                    ),
                                  ],
                                ),
                                const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'Ver detalle',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF34D399),
                                      ),
                                    ),
                                    SizedBox(width: 3),
                                    Icon(Icons.arrow_forward_rounded, color: Color(0xFF34D399), size: 14),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ] else ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _cardBg(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _cardBorder(context)),
            ),
            child: const Row(
              children: [
                Icon(Icons.event_available_rounded, size: 24, color: Color(0xFF10B981)),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'No hay eventos programados en este momento.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF8FA3AF)),
                  ),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 14),

        SizedBox(
          width: double.infinity,
          height: 48,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: ThemeService.primaryColor(context),
              foregroundColor: const Color(0xFF091417),
              elevation: 4,
              shadowColor: const Color(0xFF10B981).withValues(alpha: 0.4),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: () async {
              final created = await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const CreateEventScreen()),
              );
              if (created == true) {
                await EventService.getEvents(forceRefresh: true);
              }
            },
            icon: const Icon(Icons.add_circle_outline_rounded, size: 20, color: Color(0xFF091417)),
            label: const Text(
              'Crear Nuevo Evento Institucional',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.2,
                color: Color(0xFF091417),
              ),
            ),
          ),
        ),

        const SizedBox(height: 28),
      ],
    );
  }

  Widget _buildGestorHeader(BuildContext context, UserModel user) {
    return Row(
      children: [
        const Spacer(),
        ValueListenableBuilder<bool>(
          valueListenable: ConnectivityService.isOnlineNotifier,
          builder: (context, isOnline, _) {
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
              decoration: BoxDecoration(
                color: isOnline ? const Color(0xFF0D2821) : const Color(0xFF2E1515),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isOnline ? const Color(0xFF165942) : const Color(0xFF5A2020),
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: isOnline ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    isOnline ? 'EN LÍNEA' : 'OFFLINE',
                    style: TextStyle(
                      color: isOnline ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                      fontSize: 9.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(width: 8),
        _buildCircularMuteBell(context),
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
    final schedule = ScheduleService.getSchedule(user.id, user: user);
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
        _buildSupervisorHeader(context, user),
        const SizedBox(height: 14),
        _buildSupervisorConnectionCard(context),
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
            Text('Registros de hoy', style: TextStyle(color: ink, fontSize: 15, fontWeight: FontWeight.w700)),
            const Spacer(),
            Text(entry == null && exit == null ? 'Sin registros aún' : 'Tu asistencia', style: TextStyle(color: muted, fontSize: 12)),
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

  Widget _buildSupervisorHeader(BuildContext context, UserModel user) {
    final role = user.office.isNotEmpty ? user.office : 'Supervisor de Turno';
    return Row(children: [
      InkWell(
        onTap: () => _openPhotoViewer(user),
        borderRadius: BorderRadius.circular(30),
        child: Container(
          width: 44, height: 44,
          decoration: const BoxDecoration(color: Color(0xFF0E6868), shape: BoxShape.circle),
          child: ClipOval(child: user.photoUrl?.isNotEmpty == true
              ? AppCachedAvatar(imageUrl: user.photoUrl, name: user.fullName, size: 44, borderRadius: BorderRadius.circular(22))
              : Center(child: Text(_getInitials(user.fullName), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)))),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(user.fullName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Theme.of(context).brightness == Brightness.dark ? Colors.white : const Color(0xFF111827), fontSize: 15, fontWeight: FontWeight.w700)),
        Text(role, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFFB7C3C8) : const Color(0xFF334155), fontSize: 12)),
      ])),
      ValueListenableBuilder<bool>(
        valueListenable: ConnectivityService.isOnlineNotifier,
        builder: (context, isOnline, _) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(color: isOnline ? const Color(0xFFD1F4E3) : const Color(0xFFFEE2E2), borderRadius: BorderRadius.circular(18)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.circle, size: 8, color: isOnline ? const Color(0xFF087443) : const Color(0xFFB91C1C)),
            const SizedBox(width: 5),
            Text(isOnline ? 'En línea' : 'Sin conexión', style: TextStyle(fontSize: 11, color: isOnline ? const Color(0xFF075B37) : const Color(0xFF991B1B), fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    ]);
  }

  Widget _buildSupervisorConnectionCard(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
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
            decoration: BoxDecoration(color: dark ? const Color(0xFF182326) : const Color(0xFFF1F4F3), borderRadius: BorderRadius.circular(18)),
            child: Row(children: [
              Icon(Icons.cloud_done_outlined, size: 18, color: online ? const Color(0xFF087F73) : const Color(0xFFC2413A)),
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
    const location = 'IIAP, Sede Central, Iquitos';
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
          Row(children: [Icon(Icons.apartment_rounded, size: 16, color: muted), const SizedBox(width: 6), Text(location, style: TextStyle(color: muted, fontSize: 12))]),
          const SizedBox(height: 8),
          Row(children: [Expanded(child: Text(_getCurrentShiftLabel(), style: TextStyle(color: muted, fontSize: 12))), Text(schedule, style: TextStyle(color: ink, fontSize: 11, fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()]))]),
        ]),
      ]),
    );
  }

  Widget _buildSupervisorRoleBadge(BuildContext context, UserModel user) {
    final accentColor = ThemeService.primaryColor(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: ThemeService.containerColor(context).withValues(alpha: 0.32),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accentColor.withValues(alpha: 0.48)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.shield_outlined, color: accentColor, size: 13),
          const SizedBox(width: 5),
          Text(
            user.isAdmin ? 'ADMINISTRADOR' : 'SUPERVISOR',
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w900,
              color: accentColor,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPremiumCard({
    required BuildContext context,
    required double borderRadius,
    required Widget child,
    EdgeInsets padding = const EdgeInsets.all(16),
    List<BoxShadow> boxShadow = const [],
  }) {
    final accentColor = ThemeService.primaryColor(context);
    final cardColor = ThemeService.cardBg(context);
    final borderColor = ThemeService.cardBorder(context);
    return Container(
      padding: const EdgeInsets.all(1),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(Colors.white, accentColor, 0.3)!.withValues(alpha: 0.16),
            Color.lerp(borderColor, accentColor, 0.35)!.withValues(alpha: 0.20),
          ],
        ),
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: boxShadow,
      ),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.lerp(cardColor, accentColor, 0.16)!,
              Color.lerp(cardColor, Colors.black, 0.12)!,
            ],
          ),
          borderRadius: BorderRadius.circular(borderRadius - 1),
        ),
        child: child,
      ),
    );
  }

  Widget _buildAmbientActionIcon({
    required IconData icon,
    required Color accentColor,
  }) {
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        Positioned(
          left: -13,
          top: -13,
          child: Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              gradient: RadialGradient(
                colors: [
                  accentColor.withValues(alpha: 0.09),
                  accentColor.withValues(alpha: 0),
                ],
              ),
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: accentColor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: accentColor.withValues(alpha: 0.35)),
          ),
          child: Icon(icon, color: accentColor, size: 26),
        ),
      ],
    );
  }

  Widget _buildStyledActionCard({
    required BuildContext context,
    required IconData icon,
    required Color accentColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    double height = 170,
    IconData? watermarkIcon,
  }) {
    final themeAccent = ThemeService.primaryColor(context);
    final resolvedAccentColor = Color.lerp(accentColor, themeAccent, 0.55)!;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(
        height: height,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: _buildPremiumCard(
            context: context,
            borderRadius: 20,
            child: Stack(
              children: [
                if (watermarkIcon != null)
                  Positioned(
                    right: -28,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: ShaderMask(
                        blendMode: BlendMode.dstIn,
                        shaderCallback: (bounds) => const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Colors.white, Colors.transparent],
                          stops: [0, 0.24, 1],
                        ).createShader(bounds),
                        child: Transform.rotate(
                          angle: -0.21,
                          child: Icon(
                            watermarkIcon,
                            size: 154,
                            color: Colors.white.withValues(alpha: 0.11),
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  left: 90,
                  right: 0,
                  bottom: -90,
                  child: IgnorePointer(
                    child: Container(
                      height: 170,
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          colors: [
                            resolvedAccentColor.withValues(alpha: 0.08),
                            resolvedAccentColor.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    _buildAmbientActionIcon(icon: icon, accentColor: resolvedAccentColor),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFFF9FAFB),
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 4),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 190),
                            child: Text(
                              subtitle,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF9CA3AF),
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    _AccentArrowButton(
                      accentColor: resolvedAccentColor,
                      semanticLabel: title,
                      onPressed: onTap,
                      circular: watermarkIcon != null,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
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
              SizedBox(height: 20, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(user.fullName, style: TextStyle(color: titleColor, fontSize: 15, fontWeight: FontWeight.w700)))),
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
            Container(
              margin: const EdgeInsets.only(bottom: 18),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              decoration: BoxDecoration(color: ThemeService.containerColor(context).withValues(alpha: isDark ? 0.55 : 0.62), borderRadius: BorderRadius.circular(17)),
              child: Row(children: [Icon(Icons.cloud_queue_rounded, size: 18, color: accent), const SizedBox(width: 9), Expanded(child: Text(ConnectivityService.isOnline ? 'Conectado al servidor ·\nSincronización activa' : 'Sin conexión ·\nSincronización pendiente', style: TextStyle(color: inkColor, fontSize: 12, height: 1.2))), Text('${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}', style: TextStyle(color: inkColor, fontSize: 12, fontFeatures: const [FontFeature.tabularFigures()]))]),
            ),
            Container(
              padding: const EdgeInsets.all(20), margin: const EdgeInsets.only(bottom: 20),
              decoration: BoxDecoration(color: surface, border: Border.all(color: border), borderRadius: BorderRadius.circular(20)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(dateLabel, style: TextStyle(color: mutedColor, fontSize: 12)), const SizedBox(height: 5), SizedBox(height: 34, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('¡Hola, $firstName!', style: TextStyle(color: titleColor, fontSize: 27, fontWeight: FontWeight.w800, height: 1.1))))])), const SizedBox(width: 8), Container(width: 40, height: 40, decoration: BoxDecoration(color: ThemeService.containerColor(context), borderRadius: BorderRadius.circular(15)), child: Icon(Icons.waving_hand_rounded, color: accent, size: 24))]),
                const SizedBox(height: 16),
                Text(entry == null ? 'Qué gusto verte hoy. Tu turno está programado de ${schedule.checkInTimeFormatted} a ${schedule.checkOutTimeFormatted} y aún no registras tu entrada.' : exit == null ? 'Tu entrada quedó registrada a las ${time(entry)}. Recuerda registrar tu salida al finalizar tu jornada.' : 'Tu jornada de hoy quedó registrada. ¡Que tengas un buen día!', style: TextStyle(color: inkColor, fontSize: 14, height: 1.45)),
                const SizedBox(height: 15), Divider(height: 1, color: border), const SizedBox(height: 10),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(children: [Icon(Icons.apartment_rounded, size: 16, color: inkColor), const SizedBox(width: 6), Text('IIAP, Sede Central, Iquitos', style: TextStyle(color: inkColor, fontSize: 12))]), const SizedBox(height: 8), Row(children: [Expanded(child: Text(_isAfternoonShift ? 'Turno Tarde' : 'Turno Mañana', style: TextStyle(color: inkColor, fontSize: 12))), Text(_currentShiftTimeRange, style: TextStyle(color: titleColor, fontSize: 12, fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()]))])]),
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
            Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 9), child: Row(children: [Text('Registros de hoy', style: TextStyle(color: titleColor, fontSize: 15, fontWeight: FontWeight.w700)), const Spacer(), Text(entry == null && exit == null ? 'Sin registros aún' : 'Actualizado', style: TextStyle(color: mutedColor, fontSize: 12))])),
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

  Color _innerBoxBg(BuildContext context) {
    final hasWallpaper = WallpaperService.currentWallpaper.hasWallpaper;
    return hasWallpaper
        ? ThemeService.containerColor(context).withValues(alpha: 0.22)
        : ThemeService.containerColor(context).withValues(alpha: 0.35);
  }

  void _showNotificationFeedback(BuildContext context, bool muted) {
    AppToast.show(
      context,
      title: muted ? 'Notificaciones silenciadas' : 'Notificaciones activadas',
      subtitle: muted
          ? 'Alertas en pausa en este dispositivo.'
          : 'Alertas y turnos activos en tiempo real.',
      icon: muted ? Icons.notifications_off_rounded : Icons.notifications_active_rounded,
      accentColor: muted ? const Color(0xFFEF4444) : const Color(0xFF10B981),
    );
  }

  Widget _buildMuteNotificationBell(BuildContext context, {double iconSize = 22, EdgeInsets padding = EdgeInsets.zero}) {
    return ValueListenableBuilder<bool>(
      valueListenable: NotificationService.isMutedNotifier,
      builder: (context, isMuted, _) {
        return GestureDetector(
          onLongPress: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const NotificationsSettingsScreen(),
              ),
            );
          },
          child: IconButton(
            onPressed: () async {
              final muted = await NotificationService.toggleMute();
              if (context.mounted) {
                _showNotificationFeedback(context, muted);
              }
            },
            icon: Icon(
              isMuted ? Icons.notifications_off_rounded : Icons.notifications_none_rounded,
              color: isMuted ? const Color(0xFFEF4444) : Colors.white,
              size: iconSize,
            ),
            padding: padding,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            splashRadius: 20,
            tooltip: isMuted ? 'Notificaciones silenciadas (Tocar para activar)' : 'Notificaciones activadas (Tocar para silenciar)',
          ),
        );
      },
    );
  }

  Widget _buildCircularMuteBell(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: NotificationService.isMutedNotifier,
      builder: (context, isMuted, _) {
        return InkWell(
          onTap: () async {
            final muted = await NotificationService.toggleMute();
            if (context.mounted) {
              _showNotificationFeedback(context, muted);
            }
          },
          onLongPress: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const NotificationsSettingsScreen(),
              ),
            );
          },
          borderRadius: BorderRadius.circular(20),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: isMuted ? const Color(0xFF2B1414) : const Color(0xFF142226),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isMuted ? const Color(0xFF5A2020) : const Color(0xFF1F333B),
                  ),
                ),
                child: Icon(
                  isMuted ? Icons.notifications_off_rounded : Icons.notifications_none_rounded,
                  color: isMuted ? const Color(0xFFEF4444) : Colors.white,
                  size: 20,
                ),
              ),
              if (!isMuted)
                Positioned(
                  top: 2,
                  right: 2,
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(
                      color: Color(0xFFF59E0B),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildUserTopHeader(BuildContext context, UserModel user) {
    return Row(
      children: [
        const Spacer(),
        ValueListenableBuilder<bool>(
          valueListenable: ConnectivityService.isOnlineNotifier,
          builder: (context, isOnline, _) {
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
              decoration: BoxDecoration(
                color: isOnline ? const Color(0xFF0D2821) : const Color(0xFF2E1515),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isOnline ? const Color(0xFF165942) : const Color(0xFF5A2020),
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: isOnline ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    isOnline ? 'EN LÍNEA' : 'OFFLINE',
                    style: TextStyle(
                      color: isOnline ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.6,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(width: 10),
        _buildMuteNotificationBell(context),
      ],
    );
  }

  Widget _buildUserWelcomeProfileCard(BuildContext context, UserModel user) {
    final nameParts = user.fullName.trim().split(RegExp(r'\s+'));
    final firstName = nameParts.isNotEmpty ? nameParts.first : 'Usuario';
    final cargo = user.office.isNotEmpty ? user.office : (user.position?.isNotEmpty == true ? user.position! : 'Servidor Público');
    const dependencia = 'IIAP, Sede Central, Iquitos';

    return _buildPremiumCard(
      context: context,
      borderRadius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.3),
          blurRadius: 14,
          offset: const Offset(0, 5),
        ),
      ],
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          InkWell(
            onTap: () => _openPhotoViewer(user),
            borderRadius: BorderRadius.circular(35),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: 10,
                  top: -2,
                  child: Container(
                    width: 78,
                    height: 74,
                    decoration: const BoxDecoration(
                      gradient: RadialGradient(
                        colors: [Color(0x1710B981), Color(0x0010B981)],
                      ),
                    ),
                  ),
                ),
                Container(
                  width: 98,
                  height: 70,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(35),
                    border: Border.all(color: const Color(0xFF28404B), width: 1.5),
                    color: const Color(0xFF0D1619),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(35),
                    child: (user.photoUrl != null && user.photoUrl!.isNotEmpty)
                        ? _buildSafeAvatarImage(user.photoUrl!, placeholder: _buildDefaultOvalAvatar(user))
                        : _buildDefaultOvalAvatar(user),
                  ),
                ),
                Positioned(
                  bottom: 2,
                  right: 3,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: ConnectivityService.isOnlineNotifier,
                    builder: (context, isOnline, _) {
                      if (!isOnline) return const SizedBox.shrink();
                      return Container(
                        width: 13,
                        height: 13,
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981),
                          shape: BoxShape.circle,
                          border: Border.all(color: _cardBg(context), width: 2.2),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Hola,', style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 13.5, fontWeight: FontWeight.w600, height: 1.1)),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        firstName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900, letterSpacing: -0.3, height: 1.1),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text('$cargo • $dependencia', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF8FA3AF), fontSize: 11, fontWeight: FontWeight.w500)),
                if (user.documentNumber?.isNotEmpty == true) ...[
                  const SizedBox(height: 5),
                  Text('DNI ${user.documentNumber!.trim()}', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Color(0xFF8FA3AF), letterSpacing: 0.2)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSafeAvatarImage(String photoUrl, {required Widget placeholder}) {
    if (photoUrl.startsWith('data:image')) {
      final comma = photoUrl.indexOf(',');
      if (comma != -1) {
        try {
          final bytes = base64Decode(photoUrl.substring(comma + 1));
          return Image.memory(bytes, fit: BoxFit.cover);
        } catch (_) {}
      }
    }
    return CachedNetworkImage(
      imageUrl: photoUrl,
      fit: BoxFit.cover,
      fadeInDuration: const Duration(milliseconds: 150),
      placeholder: (_, __) => placeholder,
      errorWidget: (_, __, ___) => placeholder,
    );
  }

  Widget _buildDefaultOvalAvatar(UserModel user) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF162E2A), Color(0xFF0C191B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.person_rounded, color: Color(0xFF34D399), size: 30),
            const SizedBox(height: 2),
            Text(
              _getInitials(user.fullName),
              style: const TextStyle(color: Color(0xFF6EE7B7), fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUserJornadaDeHoyCard(
    BuildContext context,
    UserModel user,
    AttendanceModel? entry,
    AttendanceModel? exit,
  ) {
    final themeColor = ThemeService.primaryColor(context);

    return _buildPremiumCard(
      context: context,
      borderRadius: 22,
      padding: const EdgeInsets.all(16),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.25),
          blurRadius: 12,
          offset: const Offset(0, 4),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.center,
                      children: [
                        Positioned(
                          left: -12,
                          top: -12,
                          child: Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              gradient: RadialGradient(
                                colors: [
                                  themeColor.withValues(alpha: 0.09),
                                  themeColor.withValues(alpha: 0),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Icon(Icons.access_time_filled_rounded, color: themeColor, size: 17),
                      ],
                    ),
                    const SizedBox(width: 8),
                    const Flexible(
                      child: Text(
                        'Jornada de Hoy',
                        style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold, letterSpacing: 0.2),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                decoration: BoxDecoration(
                  color: const Color(0xFF18262B),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: themeColor.withValues(alpha: 0.25)),
                ),
                child: Text('${_getCurrentShiftLabel()} • En curso', style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 10, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _innerBoxBg(context),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _cardBorder(context).withValues(alpha: 0.6)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Flexible(
                            child: Text(
                              'Entrada',
                              style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 12.5, fontWeight: FontWeight.w600),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: entry != null
                                  ? (entry.status == AttendanceStatus.LATE ? const Color(0xFF38290E) : const Color(0xFF0E382B))
                                  : const Color(0xFF222E33),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                entry != null ? (entry.status == AttendanceStatus.LATE ? 'Tarde' : 'A tiempo') : 'Pendiente',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.bold,
                                  color: entry != null
                                      ? (entry.status == AttendanceStatus.LATE ? const Color(0xFFF59E0B) : const Color(0xFF10B981))
                                      : const Color(0xFF94A3B8),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        entry != null ? _formatTime(entry.timestamp) : '--:-- AM',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: entry != null ? Colors.white : const Color(0xFF64748B),
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(entry != null ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 11.5, color: entry != null ? const Color(0xFF10B981) : const Color(0xFF64748B)),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              entry != null ? (entry.observation?.isNotEmpty == true ? entry.observation! : 'Entrada confirmada') : 'Sin registro',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 10, color: Color(0xFF8FA3AF)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _innerBoxBg(context),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: _cardBorder(context).withValues(alpha: 0.6)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Flexible(
                            child: Text(
                              'Salida',
                              style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 12.5, fontWeight: FontWeight.w600),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: exit != null ? const Color(0xFF0E382B) : const Color(0xFF38290E),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                exit != null ? 'Completado' : 'Pendiente',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.bold,
                                  color: exit != null ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        exit != null ? _formatTime(exit.timestamp) : '--:-- PM',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: exit != null ? Colors.white : const Color(0xFF64748B),
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(Icons.access_time_rounded, size: 11.5, color: exit != null ? const Color(0xFF10B981) : const Color(0xFFF59E0B)),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              exit != null ? 'Salida confirmada' : 'Pendiente de registrar',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 10, color: Color(0xFF8FA3AF)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildUserAttendanceControlSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'CONTROL DE ASISTENCIA',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 0.6),
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 12),
        _buildStyledActionCard(
          context: context,
          icon: Icons.qr_code_scanner_rounded,
          accentColor: ThemeService.primaryColor(context),
          title: 'Escanear QR Institucional',
          subtitle: 'Escanea el QR proyectado para registrar tu jornada diaria.',
          onTap: () => _handleEscanearQr(context),
        ),
      ],
    );
  }

  // ===========================================================================
  // AVATARES SOLAPADOS DE PARTICIPANTES (SINCRONIZADOS EN TIEMPO REAL)
  // ===========================================================================

  static const List _avatarColorThemes = [
    {'bg': Color(0xFF5EEAD4), 'text': Color(0xFF0F172A)},
    {'bg': Color(0xFF6EE7B7), 'text': Color(0xFF0F172A)},
    {'bg': Color(0xFF93C5FD), 'text': Color(0xFF0F172A)},
    {'bg': Color(0xFFFDE68A), 'text': Color(0xFF0F172A)},
    {'bg': Color(0xFFC4B5FD), 'text': Color(0xFF0F172A)},
    {'bg': Color(0xFFFCA5A5), 'text': Color(0xFF0F172A)},
    {'bg': Color(0xFFA7F3D0), 'text': Color(0xFF0F172A)},
    {'bg': Color(0xFFFED7AA), 'text': Color(0xFF0F172A)},
  ];

  Widget _buildAttendeeAvatars(List<EventAttendeeModel> attendees) {
    if (attendees.isEmpty) {
      return Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: const Color(0xFF1A2A30),
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFF263C45)),
        ),
        child: const Icon(Icons.people_outline_rounded, size: 13, color: Color(0xFF94A3B8)),
      );
    }

    final int maxAvatarsToShow = attendees.length <= 4 ? attendees.length : 3;
    final displayList = attendees.take(maxAvatarsToShow).toList();
    final remaining = attendees.length - displayList.length;

    const double itemOffset = 15.0;
    const double avatarSize = 22.0;
    final int totalItems = displayList.length + (remaining > 0 ? 1 : 0);
    final double totalWidth = totalItems > 0 ? (totalItems - 1) * itemOffset + avatarSize : avatarSize;

    return SizedBox(
      height: 24,
      width: totalWidth,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (int i = 0; i < displayList.length; i++)
            Positioned(
              left: i * itemOffset,
              child: _buildSingleAttendeeAvatar(displayList[i], i),
            ),
          if (remaining > 0)
            Positioned(
              left: displayList.length * itemOffset,
              child: Tooltip(
                message: '+$remaining participantes registrados más',
                child: Container(
                  width: avatarSize,
                  height: avatarSize,
                  decoration: BoxDecoration(
                    color: const Color(0xFF263C45),
                    shape: BoxShape.circle,
                    border: Border.all(color: _cardBg(context), width: 2),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '+$remaining',
                    style: const TextStyle(
                      fontSize: 8,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSingleAttendeeAvatar(EventAttendeeModel attendee, int index) {
    final theme = _avatarColorThemes[index % _avatarColorThemes.length];
    final initials = _getInitials(attendee.userName);

    String? photo = attendee.photoUrl;
    if ((photo == null || photo.isEmpty) && attendee.userId.isNotEmpty) {
      final me = StorageService.currentUser;
      if (me != null && me.id == attendee.userId && me.photoUrl != null && me.photoUrl!.isNotEmpty) {
        photo = me.photoUrl;
      }
    }

    return Tooltip(
      message: attendee.userName + (attendee.userPosition != null && attendee.userPosition!.isNotEmpty ? ' (${attendee.userPosition})' : ''),
      child: Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: theme['bg'],
          shape: BoxShape.circle,
          border: Border.all(color: _cardBg(context), width: 2),
        ),
        alignment: Alignment.center,
        child: (photo != null && photo.isNotEmpty)
            ? ClipOval(
                child: CachedNetworkImage(
                  imageUrl: photo,
                  width: 22,
                  height: 22,
                  fit: BoxFit.cover,
                  memCacheWidth: 60,
                  memCacheHeight: 60,
                  fadeInDuration: const Duration(milliseconds: 100),
                  placeholder: (_, __) => Text(
                    initials,
                    style: TextStyle(
                      fontSize: initials.length > 1 ? 7.5 : 9.5,
                      fontWeight: FontWeight.w900,
                      color: theme['text'],
                    ),
                  ),
                  errorWidget: (_, __, ___) => Text(
                    initials,
                    style: TextStyle(
                      fontSize: initials.length > 1 ? 7.5 : 9.5,
                      fontWeight: FontWeight.w900,
                      color: theme['text'],
                    ),
                  ),
                ),
              )
            : Text(
                initials,
                style: TextStyle(
                  fontSize: initials.length > 1 ? 7.5 : 9.5,
                  fontWeight: FontWeight.w900,
                  color: theme['text'],
                ),
              ),
      ),
    );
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

class _AccentArrowButton extends StatefulWidget {
  final Color accentColor;
  final String semanticLabel;
  final VoidCallback onPressed;
  final bool circular;

  const _AccentArrowButton({
    required this.accentColor,
    required this.semanticLabel,
    required this.onPressed,
    this.circular = false,
  });

  @override
  State<_AccentArrowButton> createState() => _AccentArrowButtonState();
}

class _AccentArrowButtonState extends State<_AccentArrowButton> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _isPressed = true),
        onTapUp: (_) => setState(() => _isPressed = false),
        onTapCancel: () => setState(() => _isPressed = false),
        onTap: widget.onPressed,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(widget.circular ? 50 : 12),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: _isPressed
                    ? widget.accentColor.withValues(alpha: 0.2)
                    : Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(widget.circular ? 50 : 12),
                border: Border.all(
                  color: _isPressed
                      ? widget.accentColor.withValues(alpha: 0.65)
                      : Colors.white.withValues(alpha: 0.14),
                  width: 1,
                ),
              ),
              child: Icon(
                Icons.arrow_forward_rounded,
                size: 18,
                color: _isPressed ? widget.accentColor : const Color(0xFFCBD5E1),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
