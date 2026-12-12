import '../../widgets/event_image_widget.dart';
import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/event_model.dart';
import '../../services/event_service.dart';
import '../../services/storage_service.dart';
import '../../services/theme_service.dart';
import '../../services/wallpaper_service.dart';
import '../../utils/responsive.dart';
import '../qr/qr_scanner_screen.dart';
import '../qr/qr_display_screen.dart';
import '../../services/users_service.dart';
import '../../models/user_model.dart';
import 'create_event_screen.dart';
import 'event_certificate_modal.dart';
import 'event_qr_display_screen.dart';
import 'manual_attendee_modal.dart';
import '../../widgets/app_cached_avatar.dart';
import '../../widgets/app_toast.dart';

class EventDetailScreen extends StatefulWidget {
  final EventModel event;

  const EventDetailScreen({
    super.key,
    required this.event,
  });

  @override
  State<EventDetailScreen> createState() => _EventDetailScreenState();
}

class _EventDetailScreenState extends State<EventDetailScreen> {
  late EventModel _currentEvent;
  bool _isLoading = false;
  bool _isFavorite = false;
  Timer? _liveRefreshTimer;
  bool _isLiveRefreshing = false;
  bool _eventEndUiRefreshed = false;
  List _assignedManagers = [];
  Uint8List? _memoizedImageBytes;
  String? _lastDecodedUrl;

  String get _favoritesKey =>
      'favorite_events_${StorageService.currentUser?.id ?? 'guest'}';

  Future<void> _loadFavoriteStatus() async {
    final prefs = await SharedPreferences.getInstance();
    final savedIds = prefs.getStringList(_favoritesKey) ?? const <String>[];
    if (mounted) {
      setState(() => _isFavorite = savedIds.contains(_currentEvent.id));
    }
  }

  Future<void> _toggleFavorite() async {
    HapticFeedback.selectionClick();
    final prefs = await SharedPreferences.getInstance();
    final updated =
        (prefs.getStringList(_favoritesKey) ?? const <String>[]).toSet();

    final nextState = !updated.contains(_currentEvent.id);
    if (nextState) {
      updated.add(_currentEvent.id);
    } else {
      updated.remove(_currentEvent.id);
    }

    setState(() => _isFavorite = nextState);
    await prefs.setStringList(_favoritesKey, updated.toList());
  }

  Uint8List? _getOrDecodeImageBytes(String? url) {
    if (url == null || !url.startsWith('data:image')) return null;
    if (_lastDecodedUrl == url && _memoizedImageBytes != null) {
      return _memoizedImageBytes;
    }
    try {
      _lastDecodedUrl = url;
      _memoizedImageBytes = base64Decode(url.split(',').last);
      return _memoizedImageBytes;
    } catch (_) {
      return null;
    }
  }

  int _selectedTab = 0;
  String _attendeeSearchQuery = '';

  @override
  void initState() {
    super.initState();
    _currentEvent = widget.event;
    _loadFavoriteStatus();
    EventService.eventsNotifier.addListener(_onEventsUpdated);
    _startLiveRefresh();
    _loadManagers();
  }

  void _startLiveRefresh() {
    _liveRefreshTimer?.cancel();
    _liveRefreshTimer = Timer.periodic(const Duration(seconds: 6), (_) async {
      if (!mounted || _isLiveRefreshing) return;
      if (!_eventEndUiRefreshed &&
          !_currentEvent.endDate.isAfter(DateTime.now())) {
        _eventEndUiRefreshed = true;
        setState(() {});
      }
      _isLiveRefreshing = true;
      try {
        final fresh = await EventService.getEventById(_currentEvent.id);
        if (fresh != null && mounted) {
          final attendeesChanged =
              fresh.attendees.length != _currentEvent.attendees.length;
          final titleChanged = fresh.title != _currentEvent.title;
          final imageChanged = fresh.imageUrl != _currentEvent.imageUrl;
          final statusChanged = fresh.status != _currentEvent.status;
          final managersChanged =
              fresh.managerIds.length != _currentEvent.managerIds.length;

          if (attendeesChanged ||
              titleChanged ||
              imageChanged ||
              statusChanged ||
              managersChanged) {
            final hadFewer =
                fresh.attendees.length > _currentEvent.attendees.length;
            setState(() {
              _currentEvent = fresh;
              if (imageChanged) {
                _memoizedImageBytes = _getOrDecodeImageBytes(fresh.imageUrl);
              }
            });
            if (managersChanged || _assignedManagers.isEmpty) {
              _loadManagers();
            }
            if (hadFewer) {
              HapticFeedback.lightImpact();
            }
          }
        }
      } catch (_) {
      } finally {
        _isLiveRefreshing = false;
      }
    });
  }

  @override
  void dispose() {
    _liveRefreshTimer?.cancel();
    EventService.eventsNotifier.removeListener(_onEventsUpdated);
    super.dispose();
  }

  void _onEventsUpdated() {
    final updated = EventService.eventsNotifier.value.firstWhere(
      (e) => e.id == _currentEvent.id,
      orElse: () => _currentEvent,
    );
    if (mounted && updated != _currentEvent) {
      final hadFewer =
          updated.attendees.length > _currentEvent.attendees.length;
      setState(() => _currentEvent = updated);
      _loadManagers();
      if (hadFewer) {
        HapticFeedback.lightImpact();
      }
    }
  }

  Future<void> _loadManagers() async {
    try {
      final managers = await EventService.getEventManagers(_currentEvent.id);
      if (mounted) {
        setState(() => _assignedManagers = managers);
      }
    } catch (_) {}
  }

  Future<void> _handleOpenAssignManagerModal() async {
    List<UserModel> users = [];
    try {
      users = await UsersService.findAll();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error cargando colaboradores: $e'),
          backgroundColor: const Color(0xFFDC2626),
        ),
      );
      return;
    }

    if (!mounted) return;
    String searchFilter = '';

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final filtered = users.where((u) {
            final matchesSearch =
                u.fullName.toLowerCase().contains(searchFilter.toLowerCase()) ||
                    u.email.toLowerCase().contains(searchFilter.toLowerCase());
            final notCreator = u.id != _currentEvent.createdById;
            final notAlreadyManager = !_currentEvent.managerIds.contains(u.id);
            return matchesSearch && notCreator && notAlreadyManager;
          }).toList();

          return Container(
            padding: EdgeInsets.fromLTRB(
                20, 16, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
            decoration: BoxDecoration(
              color: ThemeService.cardBg(ctx),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Row(
                  children: [
                    Icon(Icons.manage_accounts_rounded,
                        color: Color(0xFF0D9488), size: 24),
                    SizedBox(width: 10),
                    Text(
                      'Asignar Gestor de Evento',
                      style:
                          TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                const Text(
                  'El usuario seleccionado obtendrá permisos completos para editar, proyectar asistencia y registrar participantes.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 14),
                TextField(
                  onChanged: (val) =>
                      setModalState(() => searchFilter = val.trim()),
                  decoration: InputDecoration(
                    hintText: 'Buscar colaborador por nombre o correo...',
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    filled: true,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: filtered.isEmpty
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'No se encontraron colaboradores disponibles para asignar.',
                              style: TextStyle(
                                  fontSize: 13, color: Color(0xFF64748B)),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (ctx, i) {
                            final u = filtered[i];
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 2),
                              leading: CircleAvatar(
                                backgroundColor: const Color(0xFF0D9488)
                                    .withValues(alpha: 0.15),
                                child: Text(
                                  u.fullName.isNotEmpty
                                      ? u.fullName[0].toUpperCase()
                                      : 'U',
                                  style: const TextStyle(
                                      color: Color(0xFF0D9488),
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                              title: Text(u.fullName,
                                  style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold)),
                              subtitle: Text(
                                  '${u.email} • ${u.role.displayName}',
                                  style: const TextStyle(fontSize: 11.5)),
                              trailing: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF0D9488),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 6),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8)),
                                ),
                                onPressed: () async {
                                  Navigator.of(ctx).pop();
                                  try {
                                    await EventService.addEventManager(
                                        _currentEvent.id, u.id);
                                    if (!mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                            '¡${u.fullName} ahora es Gestor de este evento!'),
                                        backgroundColor:
                                            const Color(0xFF0D9488),
                                      ),
                                    );
                                    _loadManagers();
                                    await EventService.getEvents(
                                        forceRefresh: true);
                                  } catch (e) {
                                    if (!mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content:
                                            Text('Error al asignar gestor: $e'),
                                        backgroundColor:
                                            const Color(0xFFDC2626),
                                      ),
                                    );
                                  }
                                },
                                child: const Text('Asignar',
                                    style: TextStyle(fontSize: 12)),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _handleDesignateManagerQr() {
    final currentUser = StorageService.currentUser;
    final canDesignate =
        currentUser?.isSuperAdmin == true || currentUser?.isAdmin == true;
    if (!canDesignate) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Acceso denegado. Se requiere uno de los siguientes roles: SUPERADMIN, ADMIN'),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      QrDisplayScreen.route(
        mode: QrMode.roleAssignment,
        targetRole: 'GESTOR_EVENTO',
        targetEventId: _currentEvent.id,
        customTitle: 'Designar Gestor del Evento',
        customSubtitle:
            'El usuario escaneará para asumir el control operativo de este evento',
        isModalView: true,
      ),
    );
  }

  Future<void> _handleRemoveManager(String userId, String userName) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Revocar Gestor de Evento'),
        content: Text(
            '¿Deseas retirar a $userName como gestor de este evento?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Sí, Retirar',
                style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await EventService.removeEventManager(_currentEvent.id, userId);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$userName ya no es gestor de este evento.')),
        );
        _loadManagers();
        await EventService.getEvents(forceRefresh: true);
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al retirar gestor: $e'),
            backgroundColor: const Color(0xFFDC2626),
          ),
        );
      }
    }
  }

  String _formatAttendeeTime(DateTime date) {
    final local = date.toLocal();
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final ampm = local.hour >= 12 ? 'p. m.' : 'a. m.';
    return '${hour.toString().padLeft(2, '0')}:$minute $ampm';
  }

  String _formatFullEventDate(DateTime start, DateTime end) {
    const weekdays = [
      'Lunes',
      'Martes',
      'Miércoles',
      'Jueves',
      'Viernes',
      'Sábado',
      'Domingo',
    ];
    const months = [
      'ene',
      'feb',
      'mar',
      'abr',
      'may',
      'jun',
      'jul',
      'ago',
      'sep',
      'oct',
      'nov',
      'dic',
    ];
    String singleDate(DateTime d) =>
        '${weekdays[d.weekday - 1]}, ${d.day} ${months[d.month - 1]} ${d.year}';

    if (start.year == end.year &&
        start.month == end.month &&
        start.day == end.day) {
      return singleDate(start);
    }
    return '${singleDate(start)} - ${end.day} ${months[end.month - 1]} ${end.year}';
  }

  String _format24HourRange(DateTime start, DateTime end) {
    String hhmm(DateTime d) =>
        '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    return '${hhmm(start)}  -  ${hhmm(end)}';
  }

  String _formatOrganizerRole(String role) {
    final clean = role.toLowerCase().trim();
    if (clean.contains('admin_evento')) return 'Admin de Evento';
    if (clean.contains('gestor')) return 'Gestor de Evento';
    if (clean.contains('admin')) return 'Administrador';
    if (clean.contains('supervisor')) return 'Supervisor';
    if (clean.contains('user') || clean.contains('employee')) {
      return 'Organizador';
    }
    return 'Creador del evento';
  }

  String _getInitials(String name) {
    if (name.trim().isEmpty) return 'OR';
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return parts[0].substring(0, parts[0].length >= 2 ? 2 : 1).toUpperCase();
  }

  ({String label, Color bg, Color fg, Color dot}) _getEventStatusChip(
      bool hasEventEnded) {
    if (_currentEvent.status == EventStatus.CANCELLED) {
      return (
        label: 'Cancelado',
        bg: const Color(0xFF991B1B),
        fg: Colors.white,
        dot: const Color(0xFFFCA5A5),
      );
    }
    if (hasEventEnded || _currentEvent.status == EventStatus.COMPLETED) {
      return (
        label: 'Finalizado',
        bg: const Color(0xFF334155),
        fg: Colors.white,
        dot: const Color(0xFFCBD5E1),
      );
    }
    if (_currentEvent.isActiveNow) {
      return (
        label: 'En curso',
        bg: const Color(0xFF14533C),
        fg: Colors.white,
        dot: const Color(0xFF4ADE80),
      );
    }
    return (
      label: 'Programado',
      bg: const Color(0xFF0F4C5C),
      fg: Colors.white,
      dot: const Color(0xFF5EEAD4),
    );
  }

  Future<void> _handleScanAttendance() async {
    final result = await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => QrScannerScreen(
          target: ScanTarget.eventAttendance,
          eventId: _currentEvent.id,
        ),
      ),
    );
    if (result == true) {
      await _fetchEventDetails();
      if (mounted) {
        AppToast.show(
          context,
          title: '¡Asistencia al evento registrada con éxito!',
          icon: Icons.check_circle_rounded,
          accentColor: const Color(0xFF10B981),
        );
      }
    }
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('¿Eliminar Evento?'),
        content: Text(
            '¿Estás seguro de cancelar y eliminar el evento "${_currentEvent.title}"? Esta acción no se puede deshacer.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child:
                const Text('Eliminar', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await EventService.deleteEvent(_currentEvent.id);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Evento eliminado')),
          );
          Navigator.of(context).pop(true);
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Error: $e'),
              backgroundColor: const Color(0xFFDC2626),
            ),
          );
        }
      }
    }
  }

  Future<void> _handleRemoveAttendee(EventAttendeeModel attendee) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.person_remove_rounded,
                color: Color(0xFFDC2626), size: 24),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                '¿Estás Seguro?',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        content: Text(
          '¿Estás seguro de eliminar a "${attendee.userName}" de la lista oficial de asistencia de este evento? Si fue un error, la persona podrá volver a registrarse.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              elevation: 0,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Eliminar',
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      setState(() => _isLoading = true);
      try {
        final idToRemove =
            attendee.id.isNotEmpty ? attendee.id : attendee.userId;
        final updated = await EventService.removeAttendee(
          eventId: _currentEvent.id,
          attendeeId: idToRemove,
        );
        if (mounted) {
          setState(() => _currentEvent = updated);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Se eliminó a ${attendee.userName} del evento.'),
              backgroundColor: const Color(0xFF16A34A),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Error al eliminar participante: $e'),
              backgroundColor: const Color(0xFFDC2626),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } finally {
        if (mounted) setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _handleManualRegisterAttendee() async {
    final updated =
        await ManualAttendeeModal.show(context, event: _currentEvent);
    if (mounted) {
      if (updated != null) {
        setState(() => _currentEvent = updated);
      }
      await _fetchEventDetails();
    }
  }

  void _handleViewCertificate() {
    final currentUser = StorageService.currentUser;
    if (currentUser == null) return;

    final cDoc = currentUser.documentNumber?.trim();
    final cEmail = currentUser.email.trim().toLowerCase();

    EventAttendeeModel myAttendee;
    try {
      myAttendee = _currentEvent.attendees.firstWhere(
        (a) =>
            (currentUser.id.isNotEmpty && a.userId == currentUser.id) ||
            (cDoc != null &&
                cDoc.isNotEmpty &&
                a.documentNumber != null &&
                a.documentNumber!.trim() == cDoc) ||
            (cEmail.isNotEmpty &&
                a.userEmail.trim().toLowerCase() == cEmail),
      );
    } catch (_) {
      myAttendee = EventAttendeeModel(
        id: '',
        userId: currentUser.id,
        userName: currentUser.fullName,
        userEmail: currentUser.email,
        userDepartment: null,
        userPosition: currentUser.position,
        documentNumber: currentUser.documentNumber,
        registeredAt: DateTime.now(),
        isExternal: false,
      );
    }

    EventCertificateModal.show(context,
        event: _currentEvent, attendee: myAttendee);
  }

  Widget _buildDetailRow({
    required IconData icon,
    required String label,
    required String value,
    required bool isDark,
    required Color primaryColor,
    VoidCallback? onTap,
  }) {
    final iconBg = isDark
        ? const Color(0xFF1E293B)
        : const Color(0xFFF1F5F4);
    final iconColor = isDark
        ? const Color(0xFF94A3B8)
        : const Color(0xFF475569);

    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: iconBg,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 19, color: iconColor),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: isDark ? Colors.white : const Color(0xFF111827),
                  ),
                ),
              ],
            ),
          ),
          if (onTap != null)
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: primaryColor,
            ),
        ],
      ),
    );

    if (onTap == null) return content;
    return InkWell(
      onTap: onTap,
      child: content,
    );
  }

  Widget _buildDescriptionContent(bool isDark) {
    final lines = _currentEvent.description
        .split(RegExp(r'[\r\n]+'))
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    if (lines.length > 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: lines.map((line) {
          final cleanText =
              line.startsWith('-') || line.startsWith('•') || line.startsWith('*')
                  ? line.substring(1).trim()
                  : line;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  width: 6,
                  height: 6,
                  decoration: const BoxDecoration(
                    color: Color(0xFF0D4F4B),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    cleanText,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: isDark
                          ? const Color(0xFFCBD5E1)
                          : const Color(0xFF334155),
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      );
    }

    return Text(
      _currentEvent.description,
      style: TextStyle(
        fontSize: 13.5,
        color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155),
        height: 1.5,
      ),
    );
  }

  Widget _buildManagersCard(BuildContext context, bool isDark) {
    final currentUser = StorageService.currentUser;
    final canDesignateQr =
        currentUser?.isAdmin == true || currentUser?.isSuperAdmin == true;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF111827) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF0D9488).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.manage_accounts_rounded,
                    color: Color(0xFF0D9488), size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Gestores del Evento (${_currentEvent.managerIds.length})',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
              ),
            ],
          ),
          if (_assignedManagers.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _assignedManagers.map((m) {
                final name = m['full_name'] ?? m['name'] ?? 'Gestor';
                final userId = m['id'] ?? '';
                return Chip(
                  avatar: CircleAvatar(
                    backgroundColor: const Color(0xFF0D9488),
                    child: Text(
                      name.isNotEmpty ? name[0].toUpperCase() : 'G',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.bold),
                    ),
                  ),
                  label: Text(name,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600)),
                  deleteIcon: const Icon(Icons.close_rounded, size: 16),
                  onDeleted: () => _handleRemoveManager(userId, name),
                  backgroundColor: isDark
                      ? const Color(0xFF1E293B)
                      : const Color(0xFFF1F5F9),
                  side: BorderSide(
                      color: const Color(0xFF0D9488).withValues(alpha: 0.3)),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20)),
                );
              }).toList(),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0D4F4B),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _handleOpenAssignManagerModal,
                  icon: const Icon(Icons.person_add_rounded, size: 16),
                  label: const Text('Asignar Gestor',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                ),
              ),
              if (canDesignateQr) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF0D4F4B),
                      side: const BorderSide(color: Color(0xFF0D4F4B)),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _handleDesignateManagerQr,
                    icon: const Icon(Icons.qr_code_2_rounded, size: 16),
                    label: const Text('Designar QR',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFilteredAttendeesList(bool isDark, bool canManage) {
    final q = _attendeeSearchQuery.trim().toLowerCase();
    final attendees = _currentEvent.attendees.where((a) {
      if (q.isEmpty) return true;
      return a.userName.toLowerCase().contains(q) ||
          (a.documentNumber != null &&
              a.documentNumber!.toLowerCase().contains(q)) ||
          (a.shift != null && a.shift!.toLowerCase().contains(q)) ||
          a.userEmail.toLowerCase().contains(q);
    }).toList();

    if (attendees.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF111827) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
              color:
                  isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0)),
        ),
        child: Center(
          child: Column(
            children: [
              Icon(Icons.people_outline_rounded,
                  size: 34, color: ThemeService.subtextColor(context)),
              const SizedBox(height: 8),
              Text(
                q.isEmpty
                    ? 'Aún no hay participantes registrados en este evento.'
                    : 'No se encontraron participantes para "$q".',
                style: TextStyle(
                    fontSize: 13, color: ThemeService.subtextColor(context)),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: attendees.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final attendee = attendees[index];
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF111827) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: isDark
                    ? const Color(0xFF1E293B)
                    : const Color(0xFFE2E8F0)),
          ),
          child: Row(
            children: [
              Builder(
                builder: (context) {
                  String? photo = attendee.photoUrl;
                  if ((photo == null || photo.isEmpty) &&
                      attendee.userId.isNotEmpty) {
                    final me = StorageService.currentUser;
                    if (me != null &&
                        me.id == attendee.userId &&
                        me.photoUrl != null &&
                        me.photoUrl!.isNotEmpty) {
                      photo = me.photoUrl;
                    }
                  }
                  if (photo != null && photo.isNotEmpty) {
                    return CircleAvatar(
                      radius: 19,
                      backgroundColor: const Color(0xFF0D4F4B),
                      backgroundImage: appCachedImageProvider(photo),
                      onBackgroundImageError: (_, __) {},
                    );
                  }
                  return CircleAvatar(
                    backgroundColor: const Color(0xFF0D4F4B),
                    radius: 19,
                    child: Text(
                      _getInitials(attendee.userName),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      attendee.userName,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5,
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      attendee.isExternal ||
                              (attendee.documentNumber != null &&
                                  attendee.documentNumber!.isNotEmpty)
                          ? [
                              if (attendee.documentNumber != null &&
                                  attendee.documentNumber!.isNotEmpty)
                                'DNI: ${attendee.documentNumber}',
                              if (attendee.institution != null &&
                                  attendee.institution!.isNotEmpty)
                                attendee.institution!,
                            ].join(' • ')
                          : '${attendee.userDepartment ?? attendee.userPosition ?? attendee.userEmail} • ${_formatAttendeeTime(attendee.registeredAt)}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: ThemeService.subtextColor(context),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (canManage)
                IconButton(
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    size: 19,
                    color: Color(0xFFEF4444),
                  ),
                  tooltip: 'Eliminar participante',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 32, minHeight: 32),
                  onPressed: _isLoading
                      ? null
                      : () => _handleRemoveAttendee(attendee),
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _fetchEventDetails() async {
    try {
      final fresh = await EventService.getEventById(_currentEvent.id);
      if (fresh != null && mounted) {
        setState(() => _currentEvent = fresh);
        await _loadManagers();
        return;
      }
      final events = await EventService.getEvents(forceRefresh: true);
      final found = events.firstWhere((e) => e.id == _currentEvent.id,
          orElse: () => _currentEvent);
      if (mounted) {
        setState(() => _currentEvent = found);
        await _loadManagers();
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        ThemeService.accentColorNotifier,
        WallpaperService.wallpaperNotifier,
      ]),
      builder: (context, _) {
        final theme = Theme.of(context);
        final isDark = theme.brightness == Brightness.dark;
        final currentUser = StorageService.currentUser;
        final isSuperAdmin = currentUser?.isSuperAdmin == true;
        final isAdmin = currentUser?.isAdmin == true || isSuperAdmin;
        final isAssignedManager = currentUser != null &&
            _currentEvent.managerIds.contains(currentUser.id);
        final canManage = currentUser != null &&
            !currentUser.isSupervisor &&
            (currentUser.canManageEvents ||
                isSuperAdmin ||
                isAdmin ||
                isAssignedManager);
        final canProjectQr = canManage;
        final isAlreadyRegistered = currentUser != null &&
            _currentEvent.isUserModelRegistered(currentUser);
        final canScanAttendance = !isAlreadyRegistered;
        final hasEventEnded =
            _currentEvent.status == EventStatus.CANCELLED ||
                _currentEvent.status == EventStatus.COMPLETED ||
                !_currentEvent.endDate.isAfter(DateTime.now());

        final hasWallpaper = WallpaperService.currentWallpaper.hasWallpaper;
        final primaryColor = ThemeService.primaryColor(context);
        final bgColor = hasWallpaper
            ? Colors.transparent
            : (isDark ? ThemeService.scaffoldBg(context) : const Color(0xFFF6F8F7));
        final cardBg = hasWallpaper
            ? ThemeService.cardBg(context).withValues(alpha: 0.88)
            : (isDark ? ThemeService.cardBg(context) : Colors.white);
        final cardBorder = isDark
            ? ThemeService.cardBorder(context)
            : const Color(0xFFE2E8F0);
        final statusChip = _getEventStatusChip(hasEventEnded);

        final organizerName = _currentEvent.createdByName.isNotEmpty
            ? _currentEvent.createdByName
            : 'Organización IIAP';
        final organizerSubtitle = [
          _formatOrganizerRole(_currentEvent.createdByRole),
          if (_currentEvent.organizationalUnit != null &&
              _currentEvent.organizationalUnit!.trim().isNotEmpty)
            _currentEvent.organizationalUnit!.trim()
          else
            _currentEvent.displayTypeName,
        ].join(' · ');

        final confirmedCount = _currentEvent.attendees.isNotEmpty
            ? _currentEvent.attendees.length
            : _currentEvent.attendeesCount;

        return Scaffold(
          backgroundColor: bgColor,
          body: SafeArea(
            child: Column(
              children: [
                // 1. HEADER ESTILO NUEVO (Botón circular atrás + Título + Botón circular favorito / acciones)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: Row(
                    children: [
                      _HeaderCircleButton(
                        icon: Icons.arrow_back_rounded,
                        isDark: isDark,
                        tooltip: 'Volver',
                        onTap: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          'Detalle del evento',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF111827),
                          ),
                        ),
                      ),
                      if (canManage && !_currentEvent.isEventosMirror) ...[
                        _HeaderCircleButton(
                          icon: Icons.edit_outlined,
                          isDark: isDark,
                          tooltip: 'Editar evento',
                          onTap: () async {
                            final updated = await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => CreateEventScreen(
                                    eventToEdit: _currentEvent),
                              ),
                            );
                            if (updated != null) {
                              if (updated is EventModel) {
                                setState(() => _currentEvent = updated);
                              }
                              await _fetchEventDetails();
                            }
                          },
                        ),
                        const SizedBox(width: 8),
                        _HeaderCircleButton(
                          icon: Icons.delete_outline_rounded,
                          iconColor: const Color(0xFFDC2626),
                          isDark: isDark,
                          tooltip: 'Eliminar evento',
                          onTap: _confirmDelete,
                        ),
                        const SizedBox(width: 8),
                      ],
                      _HeaderCircleButton(
                        icon: _isFavorite
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        iconColor: _isFavorite
                            ? const Color(0xFFEF4444)
                            : const Color(0xFF7F1D1D),
                        isDark: isDark,
                        tooltip: 'Favorito',
                        onTap: _toggleFavorite,
                      ),
                    ],
                  ),
                ),

                Divider(height: 1, color: cardBorder),

                // 2. CONTENIDO DESPLAZABLE
                Expanded(
                  child: RefreshIndicator(
                    color: primaryColor,
                    backgroundColor: cardBg,
                    onRefresh: _fetchEventDetails,
                    child: SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
                      child: Responsive.constrained(
                        context,
                        maxTabletWidth: 760,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // IMAGEN DEL EVENTO CON BADGES SUPERIORES
                            GestureDetector(
                              onTap: (_currentEvent.imageUrl != null &&
                                      _currentEvent.imageUrl!.trim().isNotEmpty)
                                  ? () => EventImageWidget.showFullScreen(
                                        context,
                                        _currentEvent.imageUrl,
                                        title: _currentEvent.title,
                                      )
                                  : null,
                              child: Container(
                                height: 210,
                                width: double.infinity,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(22),
                                  color: isDark
                                      ? const Color(0xFF1E293B)
                                      : const Color(0xFFE2E8F0),
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(22),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      if (_currentEvent.imageUrl != null &&
                                          _currentEvent.imageUrl!
                                              .trim()
                                              .isNotEmpty)
                                        Hero(
                                          tag:
                                              'event_image_hero_${_currentEvent.imageUrl.hashCode}',
                                          child: EventImageWidget(
                                            imageUrl: _currentEvent.imageUrl,
                                            fit: BoxFit.cover,
                                            height: 210,
                                            width: double.infinity,
                                            fallbackWidget:
                                                _buildDefaultBanner(isDark),
                                          ),
                                        )
                                      else
                                        _buildDefaultBanner(isDark),

                                      // Badges flotantes arriba a la izquierda (• En curso + Presencial/Tipo)
                                      Positioned(
                                        top: 14,
                                        left: 14,
                                        right: 14,
                                        child: Wrap(
                                          spacing: 8,
                                          runSpacing: 6,
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 11,
                                                      vertical: 5),
                                              decoration: BoxDecoration(
                                                color: statusChip.bg,
                                                borderRadius:
                                                    BorderRadius.circular(20),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Container(
                                                    width: 7,
                                                    height: 7,
                                                    decoration: BoxDecoration(
                                                      color: statusChip.dot,
                                                      shape: BoxShape.circle,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Text(
                                                    statusChip.label,
                                                    style: TextStyle(
                                                      color: statusChip.fg,
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 5),
                                              decoration: BoxDecoration(
                                                color: Colors.white
                                                    .withValues(alpha: 0.94),
                                                borderRadius:
                                                    BorderRadius.circular(20),
                                              ),
                                              child: Text(
                                                _currentEvent.displayTypeName,
                                                style: const TextStyle(
                                                  color: Color(0xFF1E293B),
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),

                            const SizedBox(height: 20),

                            // TÍTULO DEL EVENTO
                            Text(
                              _currentEvent.title,
                              style: TextStyle(
                                fontSize: 25,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                                height: 1.18,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF111827),
                              ),
                            ),

                            const SizedBox(height: 16),

                            // BLOQUE DEL CREADOR / ORGANIZADOR
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 21,
                                  backgroundColor: const Color(0xFF0D4F4B),
                                  child: Text(
                                    _getInitials(organizerName),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        organizerName,
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: isDark
                                              ? Colors.white
                                              : const Color(0xFF111827),
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        organizerSubtitle,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color: isDark
                                              ? const Color(0xFF94A3B8)
                                              : const Color(0xFF475569),
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 20),

                            // TARJETA UNIFICADA DE 4 FILAS (Fecha, Horario, Ubicación, Asistencia)
                            Container(
                              decoration: BoxDecoration(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(22),
                                border: Border.all(color: cardBorder),
                              ),
                              child: Column(
                                children: [
                                  _buildDetailRow(
                                    icon: Icons.calendar_today_outlined,
                                    label: 'Fecha',
                                    value: _formatFullEventDate(
                                      _currentEvent.startDate,
                                      _currentEvent.endDate,
                                    ),
                                    isDark: isDark,
                                    primaryColor: primaryColor,
                                  ),
                                  Divider(height: 1, color: cardBorder),
                                  _buildDetailRow(
                                    icon: Icons.access_time_rounded,
                                    label: 'Horario',
                                    value: _format24HourRange(
                                      _currentEvent.startDate,
                                      _currentEvent.endDate,
                                    ),
                                    isDark: isDark,
                                    primaryColor: primaryColor,
                                  ),
                                  Divider(height: 1, color: cardBorder),
                                  _buildDetailRow(
                                    icon: Icons.location_on_outlined,
                                    label: 'Ubicación',
                                    value: _currentEvent.location,
                                    isDark: isDark,
                                    primaryColor: primaryColor,
                                  ),
                                  Divider(height: 1, color: cardBorder),
                                  _buildDetailRow(
                                    icon: Icons.people_outline_rounded,
                                    label: 'Asistencia',
                                    value: confirmedCount == 1
                                        ? '1 persona confirmada'
                                        : '$confirmedCount personas confirmadas',
                                    isDark: isDark,
                                    primaryColor: primaryColor,
                                    onTap: () {
                                      setState(() {
                                        _selectedTab =
                                            _selectedTab == 2 ? 0 : 2;
                                      });
                                    },
                                  ),
                                ],
                              ),
                            ),

                            // LISTA DESPLEGABLE DE PARTICIPANTES AL TOCAR LA FILA DE ASISTENCIA
                            if (_selectedTab == 2) ...[
                              const SizedBox(height: 16),
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: cardBorder),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Text(
                                          'Participantes ($confirmedCount)',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 15,
                                            color: isDark
                                                ? Colors.white
                                                : const Color(0xFF111827),
                                          ),
                                        ),
                                        const Spacer(),
                                        if (canManage)
                                          ElevatedButton.icon(
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor:
                                                  const Color(0xFF0D4F4B),
                                              foregroundColor: Colors.white,
                                              elevation: 0,
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 8),
                                              shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                          10)),
                                            ),
                                            onPressed:
                                                _handleManualRegisterAttendee,
                                            icon: const Icon(
                                                Icons.person_add_rounded,
                                                size: 15),
                                            label: const Text('+ Registrar',
                                                style: TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 12)),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    TextField(
                                      onChanged: (val) => setState(
                                          () => _attendeeSearchQuery = val),
                                      decoration: InputDecoration(
                                        hintText:
                                            'Buscar por nombre, correo, DNI...',
                                        hintStyle: TextStyle(
                                            fontSize: 12.5,
                                            color: ThemeService.subtextColor(
                                                context)),
                                        prefixIcon: Icon(Icons.search_rounded,
                                            size: 20,
                                            color: ThemeService.subtextColor(
                                                context)),
                                        filled: true,
                                        fillColor: isDark
                                            ? const Color(0xFF0F172A)
                                            : const Color(0xFFF1F5F9),
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                                vertical: 0, horizontal: 12),
                                        border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          borderSide: BorderSide.none,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 10),
                              _buildFilteredAttendeesList(isDark, canManage),
                            ],

                            // DESCRIPCIÓN Y TEMARIO (SI TIENE)
                            if (_currentEvent.description
                                .trim()
                                .isNotEmpty) ...[
                              const SizedBox(height: 16),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: cardBorder),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Descripción',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: isDark
                                            ? Colors.white
                                            : const Color(0xFF111827),
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    _buildDescriptionContent(isDark),
                                  ],
                                ),
                              ),
                            ],

                            // CONSTANCIA DE ASISTENCIA SI YA REGISTRÓ
                            if (isAlreadyRegistered) ...[
                              const SizedBox(height: 16),
                              Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF0D2F2B)
                                      : const Color(0xFFE6F4F1),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: const Color(0xFF0D4F4B)
                                        .withValues(alpha: 0.35),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF0D4F4B)
                                            .withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Icon(
                                        Icons.verified_rounded,
                                        color: isDark
                                            ? const Color(0xFF5EEAD4)
                                            : const Color(0xFF0D4F4B),
                                        size: 24,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '¡Asistencia Confirmada!',
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14,
                                              color: isDark
                                                  ? Colors.white
                                                  : const Color(0xFF0D4F4B),
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            'Descarga tu constancia oficial en PDF.',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: isDark
                                                  ? const Color(0xFF94A3B8)
                                                  : const Color(0xFF475569),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor:
                                            const Color(0xFF0D4F4B),
                                        foregroundColor: Colors.white,
                                        elevation: 0,
                                        shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(12)),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 12, vertical: 10),
                                      ),
                                      onPressed: _handleViewCertificate,
                                      icon: const Icon(
                                          Icons.picture_as_pdf_rounded,
                                          size: 16),
                                      label: const Text('Constancia',
                                          style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 12)),
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            // CONTROLES DE GESTIÓN Y QR PARA ORGANIZADORES
                            if (canProjectQr) ...[
                              const SizedBox(height: 16),
                              SizedBox(
                                width: double.infinity,
                                height: 48,
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF0D4F4B),
                                    foregroundColor: Colors.white,
                                    elevation: 0,
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(14)),
                                  ),
                                  onPressed: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => EventQrDisplayScreen(
                                          event: _currentEvent,
                                          initialMode: EventQrMode.registered,
                                        ),
                                      ),
                                    );
                                  },
                                  icon: const Icon(Icons.qr_code_2_rounded,
                                      size: 20),
                                  label: const Text(
                                    'Proyectar Código QR del Evento',
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13.5),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                              _buildManagersCard(context, isDark),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // BOTÓN DE CONFIRMAR ASISTENCIA (SE OCULTA AUTOMÁTICAMENTE AL FINALIZAR EL EVENTO)
          bottomNavigationBar: (canScanAttendance &&
                  !isAlreadyRegistered &&
                  !hasEventEnded &&
                  _currentEvent.requiresAttendance &&
                  _currentEvent.status != EventStatus.CANCELLED)
              ? SafeArea(
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
                    decoration: BoxDecoration(
                      color: bgColor,
                      border: Border(
                        top: BorderSide(color: cardBorder, width: 0.8),
                      ),
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0D4F4B),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16)),
                        ),
                        onPressed: _handleScanAttendance,
                        icon: const Icon(Icons.qr_code_scanner_rounded,
                            size: 20),
                        label: const Text(
                          'Confirmar Asistencia',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 15),
                        ),
                      ),
                    ),
                  ),
                )
              : null,
        );
      },
    );
  }

  Widget _buildDefaultBanner(bool isDark) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const [Color(0xFF0D3B38), Color(0xFF1E293B)]
              : const [Color(0xFF0D4F4B), Color(0xFF1F6E68)],
        ),
      ),
      child: Center(
        child: Icon(
          Icons.event_available_rounded,
          color: Colors.white.withValues(alpha: 0.35),
          size: 56,
        ),
      ),
    );
  }
}

class _HeaderCircleButton extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final bool isDark;
  final String tooltip;
  final VoidCallback onTap;

  const _HeaderCircleButton({
    required this.icon,
    this.iconColor,
    required this.isDark,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: isDark ? const Color(0xFF1E293B) : const Color(0xFFEDF1F0),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(
              icon,
              size: 19,
              color: iconColor ??
                  (isDark ? Colors.white : const Color(0xFF1E293B)),
            ),
          ),
        ),
      ),
    );
  }
}
