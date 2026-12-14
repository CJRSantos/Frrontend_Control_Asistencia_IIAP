import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/event_model.dart';
import '../../models/user_model.dart';
import '../../services/event_service.dart';
import '../../services/storage_service.dart';
import '../../services/theme_service.dart';
import '../../services/wallpaper_service.dart';
import '../../utils/responsive.dart';
import '../../widgets/event_image_widget.dart';
import '../events/create_event_screen.dart';
import '../events/event_detail_screen.dart';
import '../events/event_qr_generator_screen.dart';

enum _AdminEventFilter { all, active, upcoming, finished }

class EventAdminEventsTab extends StatefulWidget {
  const EventAdminEventsTab({super.key});

  @override
  State<EventAdminEventsTab> createState() => _EventAdminEventsTabState();
}

class _EventAdminEventsTabState extends State<EventAdminEventsTab> {
  final TextEditingController _searchController = TextEditingController();
  _AdminEventFilter _filter = _AdminEventFilter.all;
  String _query = '';
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _loadEvents(forceRefresh: EventService.eventsNotifier.value.isEmpty);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadEvents({bool forceRefresh = false}) async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      await EventService.getEvents(forceRefresh: forceRefresh);
    } catch (_) {
      // EventService mantiene la caché local en caso de error de red.
    } finally {
      if (mounted) setState(() => _isLoading = false);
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
          opacity:
              CurvedAnimation(parent: animation, curve: Curves.easeOutQuad),
          child: child,
        );
      },
    );
  }

  bool _isFinished(EventModel event, DateTime now) {
    return event.status == EventStatus.CANCELLED ||
        event.status == EventStatus.COMPLETED ||
        !event.endDate.isAfter(now);
  }

  bool _isActive(EventModel event, DateTime now) {
    return !_isFinished(event, now) && !event.startDate.isAfter(now);
  }

  List<EventModel> _applyFilters(List<EventModel> events, DateTime now) {
    final q = _query.trim().toLowerCase();
    final filtered = events.where((event) {
      if (q.isNotEmpty) {
        final haystack = [
          event.title,
          event.location,
          event.description,
          event.createdByName,
          event.displayTypeName,
          event.organizationalUnit ?? '',
        ].join(' ').toLowerCase();
        if (!haystack.contains(q)) return false;
      }

      final finished = _isFinished(event, now);
      final active = _isActive(event, now);
      return switch (_filter) {
        _AdminEventFilter.all => true,
        _AdminEventFilter.active => active,
        _AdminEventFilter.upcoming => !finished && !active,
        _AdminEventFilter.finished => finished,
      };
    }).toList();

    int bucket(EventModel event) {
      if (_isActive(event, now)) return 0;
      if (!_isFinished(event, now)) return 1;
      return 2;
    }

    filtered.sort((a, b) {
      final bucketCompare = bucket(a).compareTo(bucket(b));
      if (bucketCompare != 0) return bucketCompare;
      if (bucket(a) == 2) {
        return b.startDate.compareTo(a.startDate);
      }
      return a.startDate.compareTo(b.startDate);
    });
    return filtered;
  }

  String _formatSchedule(EventModel event, DateTime now) {
    const weekdays = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];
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
    final today = DateUtils.dateOnly(now);
    final eventDay = DateUtils.dateOnly(event.startDate);
    final dayDiff = eventDay.difference(today).inDays;

    final dayLabel = switch (dayDiff) {
      0 => 'Hoy',
      1 => 'Mañana',
      -1 => 'Ayer',
      _ =>
        '${weekdays[event.startDate.weekday - 1]}, ${event.startDate.day} ${months[event.startDate.month - 1]}',
    };

    String hm(DateTime dt) =>
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

    final timeRange = '${hm(event.startDate)} - ${hm(event.endDate)}';
    final location = event.location.trim();
    if (location.isEmpty) {
      return '$dayLabel · $timeRange';
    }
    return '$dayLabel · $timeRange · $location';
  }

  String _attendeesLabel(EventModel event, DateTime now) {
    final count = math.max(event.attendeesCount, event.attendees.length);
    if (_isActive(event, now)) {
      return '$count ${count == 1 ? 'asistente validado' : 'asistentes validados'}';
    }
    if (!_isFinished(event, now)) {
      return '$count ${count == 1 ? 'inscrito confirmado' : 'inscritos confirmados'}';
    }
    return '$count ${count == 1 ? 'asistente registrado' : 'asistentes registrados'}';
  }

  Future<void> _openCreateEvent() async {
    final result = await Navigator.of(context).push(
      _fastRoute(const CreateEventScreen()),
    );
    if (result != null && mounted) {
      await _loadEvents(forceRefresh: true);
      if (mounted && result is EventModel) {
        ScaffoldMessenger.of(context)
          ..removeCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('Evento "${result.title}" publicado.')),
          );
      }
    }
  }

  Future<void> _openEventDetail(EventModel event) async {
    await Navigator.of(context).push(
      _fastRoute(EventDetailScreen(event: event)),
    );
    if (mounted) {
      await _loadEvents(forceRefresh: true);
    }
  }

  Future<void> _openEventQr(EventModel event) async {
    await Navigator.of(context).push(
      _fastRoute(EventQrGeneratorScreen(initialEventId: event.id)),
    );
    if (mounted) {
      await _loadEvents(forceRefresh: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        ThemeService.themeModeNotifier,
        ThemeService.accentColorNotifier,
        WallpaperService.wallpaperNotifier,
      ]),
      builder: (context, _) {
        final theme = Theme.of(context);
        final isDark = theme.brightness == Brightness.dark;
        final hasWallpaper = WallpaperService.currentWallpaper.hasWallpaper;
        final accent = ThemeService.primaryColor(context);
        final onAccent = accent.computeLuminance() > 0.48
            ? const Color(0xFF102027)
            : Colors.white;
        final surface = hasWallpaper
            ? ThemeService.cardBg(context).withValues(alpha: 0.9)
            : ThemeService.cardBg(context);
        final border = ThemeService.cardBorder(context);
        final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
        final mutedColor =
            isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

        return ValueListenableBuilder<UserModel?>(
          valueListenable: StorageService.currentUserNotifier,
          builder: (context, notifierUser, _) {
            final currentUser = notifierUser ?? StorageService.currentUser;
            final canCreate = currentUser != null &&
                !currentUser.isSupervisor &&
                currentUser.canManageEvents;

            return Scaffold(
              backgroundColor: hasWallpaper
                  ? Colors.transparent
                  : ThemeService.scaffoldBg(context),
              body: SafeArea(
                bottom: false,
                child: ValueListenableBuilder<List<EventModel>>(
                  valueListenable: EventService.eventsNotifier,
                  builder: (context, allEvents, _) {
                    final now = DateTime.now();
                    final visibleEvents = _applyFilters(allEvents, now);

                    return Column(
                      children: [
                        _buildHeader(
                          context,
                          surface: surface,
                          border: border,
                          accent: accent,
                          onAccent: onAccent,
                          titleColor: titleColor,
                          mutedColor: mutedColor,
                          canCreate: canCreate,
                        ),
                        Expanded(
                          child: RefreshIndicator(
                            onRefresh: () => _loadEvents(forceRefresh: true),
                            color: accent,
                            child: Responsive.constrained(
                              context,
                              maxTabletWidth: 700,
                              child: ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding:
                                    const EdgeInsets.fromLTRB(16, 14, 16, 28),
                                children: [
                                  _buildSearchField(
                                    surface: surface,
                                    border: border,
                                    accent: accent,
                                    titleColor: titleColor,
                                    mutedColor: mutedColor,
                                  ),
                                  const SizedBox(height: 12),
                                  _buildFilterChips(
                                    allCount: allEvents.length,
                                    isDark: isDark,
                                    surface: surface,
                                    border: border,
                                    accent: accent,
                                    onAccent: onAccent,
                                    mutedColor: mutedColor,
                                  ),
                                  const SizedBox(height: 14),
                                  if (_isLoading && allEvents.isEmpty)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 64),
                                      child: Center(
                                        child: CircularProgressIndicator(
                                            color: accent),
                                      ),
                                    )
                                  else if (visibleEvents.isEmpty)
                                    _buildEmptyState(
                                      allEmpty: allEvents.isEmpty,
                                      surface: surface,
                                      border: border,
                                      accent: accent,
                                      onAccent: onAccent,
                                      titleColor: titleColor,
                                      mutedColor: mutedColor,
                                      canCreate: canCreate,
                                    )
                                  else
                                    for (var i = 0;
                                        i < visibleEvents.length;
                                        i++) ...[
                                      _buildEventCard(
                                        context,
                                        visibleEvents[i],
                                        now: now,
                                        isDark: isDark,
                                        surface: surface,
                                        border: border,
                                        accent: accent,
                                        onAccent: onAccent,
                                        titleColor: titleColor,
                                        mutedColor: mutedColor,
                                      ),
                                      if (i < visibleEvents.length - 1)
                                        const SizedBox(height: 14),
                                    ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildHeader(
    BuildContext context, {
    required Color surface,
    required Color border,
    required Color accent,
    required Color onAccent,
    required Color titleColor,
    required Color mutedColor,
    required bool canCreate,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: surface,
        border: Border(bottom: BorderSide(color: border)),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: accent,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.event_note_rounded,
              color: onAccent,
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Eventos',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: titleColor,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    height: 1.1,
                  ),
                ),
                Text(
                  'Gestión del administrador',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: mutedColor,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (canCreate) ...[
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: _openCreateEvent,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text(
                'Crear evento',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: onAccent,
                elevation: 0,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                shape: const StadiumBorder(),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSearchField({
    required Color surface,
    required Color border,
    required Color accent,
    required Color titleColor,
    required Color mutedColor,
  }) {
    return TextField(
      controller: _searchController,
      onChanged: (value) => setState(() => _query = value),
      style: TextStyle(color: titleColor, fontSize: 13.5),
      decoration: InputDecoration(
        hintText: 'Buscar evento por nombre o sede...',
        hintStyle: TextStyle(color: mutedColor, fontSize: 13.5),
        prefixIcon: Icon(Icons.search_rounded, color: mutedColor, size: 20),
        suffixIcon: _query.isNotEmpty
            ? IconButton(
                tooltip: 'Limpiar búsqueda',
                onPressed: () {
                  _searchController.clear();
                  setState(() => _query = '');
                },
                icon: Icon(Icons.close_rounded, color: mutedColor, size: 18),
              )
            : null,
        filled: true,
        fillColor: surface,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(26),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(26),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(26),
          borderSide: BorderSide(color: accent, width: 1.4),
        ),
      ),
    );
  }

  Widget _buildFilterChips({
    required int allCount,
    required bool isDark,
    required Color surface,
    required Color border,
    required Color accent,
    required Color onAccent,
    required Color mutedColor,
  }) {
    final chips = [
      (_AdminEventFilter.all, 'Todos ($allCount)'),
      (_AdminEventFilter.active, 'En curso'),
      (_AdminEventFilter.upcoming, 'Próximos'),
      (_AdminEventFilter.finished, 'Finalizados'),
    ];

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (filter, label) in chips)
          InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: () => setState(() => _filter = filter),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: _filter == filter
                    ? accent
                    : (isDark ? surface : const Color(0xFFF3F6F6)),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: _filter == filter ? accent : border,
                ),
              ),
              child: Text(
                label,
                style: TextStyle(
                  color: _filter == filter
                      ? onAccent
                      : (isDark ? const Color(0xFFE2E8F0) : mutedColor),
                  fontSize: 12.5,
                  fontWeight:
                      _filter == filter ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildEmptyState({
    required bool allEmpty,
    required Color surface,
    required Color border,
    required Color accent,
    required Color onAccent,
    required Color titleColor,
    required Color mutedColor,
    required bool canCreate,
  }) {
    final hasActiveFilters =
        _query.trim().isNotEmpty || _filter != _AdminEventFilter.all;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
      ),
      child: Column(
        children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: accent.withValues(alpha: 0.12),
            child: Icon(Icons.event_busy_rounded, color: accent, size: 28),
          ),
          const SizedBox(height: 14),
          Text(
            allEmpty
                ? 'No hay eventos registrados'
                : 'No hay eventos en esta vista',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: titleColor,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            hasActiveFilters
                ? 'Prueba con otro filtro o limpia la búsqueda actual.'
                : 'Crea un evento institucional para empezar a controlar la asistencia.',
            textAlign: TextAlign.center,
            style: TextStyle(color: mutedColor, fontSize: 13),
          ),
          const SizedBox(height: 16),
          if (hasActiveFilters)
            OutlinedButton.icon(
              onPressed: () {
                _searchController.clear();
                setState(() {
                  _query = '';
                  _filter = _AdminEventFilter.all;
                });
              },
              icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
              label: const Text('Mostrar todos'),
            )
          else if (canCreate)
            FilledButton.icon(
              onPressed: _openCreateEvent,
              style: FilledButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: onAccent,
              ),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Crear evento'),
            ),
        ],
      ),
    );
  }

  Widget _buildEventCard(
    BuildContext context,
    EventModel event, {
    required DateTime now,
    required bool isDark,
    required Color surface,
    required Color border,
    required Color accent,
    required Color onAccent,
    required Color titleColor,
    required Color mutedColor,
  }) {
    final finished = _isFinished(event, now);
    final active = _isActive(event, now);
    final statusLabel = active
        ? 'En curso'
        : (finished ? 'Finalizado' : 'Próximo');
    final modalityLabel = event.displayModality?.label;
    final hasImage =
        event.imageUrl != null && event.imageUrl!.trim().isNotEmpty;
    final canGenerateQr = !finished && event.requiresAttendance;

    final Color statusBg = active
        ? (isDark ? const Color(0xFF134E4A) : const Color(0xFFD1FAE5))
        : (finished
            ? (isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9))
            : (isDark ? const Color(0xFF1E293B) : Colors.white));
    final Color statusFg = active
        ? (isDark ? const Color(0xFF6EE7B7) : const Color(0xFF065F46))
        : (finished
            ? (isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569))
            : (isDark ? const Color(0xFFE2E8F0) : const Color(0xFF0F172A)));

    Widget badgePill(String text, {required Color bg, required Color fg}) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.1)
                : Colors.black.withValues(alpha: 0.06),
          ),
        ),
        child: Text(
          text,
          style: TextStyle(
            color: fg,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }

    final badgesRow = Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        badgePill(statusLabel, bg: statusBg, fg: statusFg),
        if (modalityLabel != null)
          badgePill(
            modalityLabel,
            bg: isDark
                ? const Color(0xFF0F172A).withValues(alpha: 0.9)
                : Colors.white.withValues(alpha: 0.94),
            fg: isDark ? Colors.white : const Color(0xFF0F172A),
          ),
      ],
    );

    return Container(
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.16 : 0.03),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasImage)
            SizedBox(
              height: 148,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  GestureDetector(
                    onTap: () => EventImageWidget.showFullScreen(
                      context,
                      event.imageUrl,
                      title: event.title,
                    ),
                    child: EventImageWidget(
                      imageUrl: event.imageUrl,
                      height: 148,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
                  ),
                  Positioned(
                    left: 12,
                    top: 12,
                    right: 12,
                    child: badgesRow,
                  ),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: badgesRow,
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  event.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: titleColor,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _formatSchedule(event, now),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: mutedColor,
                    fontSize: 12.5,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 6),
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => _openEventDetail(event),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            _attendeesLabel(event, now),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: accent,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              decoration: TextDecoration.underline,
                              decorationColor: accent,
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 16,
                          color: accent,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed:
                            canGenerateQr ? () => _openEventQr(event) : null,
                        icon: const Icon(Icons.qr_code_2_rounded, size: 17),
                        label: const Text(
                          'Ver QR',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: onAccent,
                          disabledBackgroundColor: isDark
                              ? const Color(0xFF1E293B)
                              : const Color(0xFFF1F5F9),
                          disabledForegroundColor: isDark
                              ? const Color(0xFF64748B)
                              : const Color(0xFF94A3B8),
                          elevation: 0,
                          minimumSize: const Size(0, 42),
                          shape: const StadiumBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _openEventDetail(event),
                        icon: const Icon(Icons.visibility_outlined, size: 17),
                        label: const Text(
                          'Ver detalle',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: titleColor,
                          side: BorderSide(color: border),
                          minimumSize: const Size(0, 42),
                          shape: const StadiumBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
