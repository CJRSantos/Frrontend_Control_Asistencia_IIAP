import '../../widgets/event_image_widget.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/event_model.dart';
import '../../models/user_model.dart';
import '../../services/event_service.dart';
import '../../services/storage_service.dart';
import '../../services/theme_service.dart';
import '../../utils/responsive.dart';
import 'create_event_screen.dart';
import 'event_detail_screen.dart';

class EventsListScreen extends StatefulWidget {
  const EventsListScreen({super.key});

  @override
  State<EventsListScreen> createState() => _EventsListScreenState();
}

class _EventsListScreenState extends State<EventsListScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  bool _isLoading = true;
  String _searchQuery = '';
  Set<String> _favoriteEventIds = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this);
    _tabController.addListener(() => setState(() {}));
    _loadEvents();
    _loadFavorites();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadEvents() async {
    setState(() => _isLoading = true);
    try {
      await EventService.getEvents();
    } catch (_) {}
    if (mounted) setState(() => _isLoading = false);
  }

  String get _favoritesKey =>
      'favorite_events_${StorageService.currentUser?.id ?? 'guest'}';

  Future<void> _loadFavorites() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => _favoriteEventIds =
        (prefs.getStringList(_favoritesKey) ?? const <String>[]).toSet());
  }

  Future<void> _toggleFavorite(EventModel event) async {
    final updated = Set<String>.from(_favoriteEventIds);
    if (!updated.add(event.id)) updated.remove(event.id);
    setState(() => _favoriteEventIds = updated);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_favoritesKey, updated.toList());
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

  String _formatDate(DateTime date) {
    const months = [
      'Ene',
      'Feb',
      'Mar',
      'Abr',
      'May',
      'Jun',
      'Jul',
      'Ago',
      'Set',
      'Oct',
      'Nov',
      'Dic'
    ];
    return '${date.day.toString().padLeft(2, '0')} ${months[date.month - 1]} ${date.year}';
  }

  String _formatTime(DateTime date) {
    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    final minute = date.minute.toString().padLeft(2, '0');
    final ampm = date.hour >= 12 ? 'p. m.' : 'a. m.';
    return '${hour.toString().padLeft(2, '0')}:$minute $ampm';
  }

  List<EventModel> _filterEvents(
      List<EventModel> allEvents, int tabIndex, UserModel? currentUser) {
    final query = _searchQuery.toLowerCase().trim();
    final now = DateTime.now();

    return allEvents.where((e) {
      final matchesQuery = query.isEmpty ||
          e.title.toLowerCase().contains(query) ||
          e.location.toLowerCase().contains(query) ||
          e.description.toLowerCase().contains(query);

      if (!matchesQuery) return false;

      final isFinished = e.status == EventStatus.CANCELLED ||
          e.status == EventStatus.COMPLETED ||
          !e.endDate.isAfter(now);
      if (tabIndex == 1) {
        // En curso o próximos
        return !isFinished;
      } else if (tabIndex == 2) {
        return isFinished;
      } else if (tabIndex == 3) {
        // Mis Asistencias
        return currentUser != null && e.isUserModelRegistered(currentUser);
      } else if (tabIndex == 4) {
        return _favoriteEventIds.contains(e.id);
      }
      return true; // Todos
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final currentUser = StorageService.currentUser;
    final canCreate = currentUser?.canManageAttendanceQr == true;
    const filterLabels = [
      'Todos',
      'Próximos',
      'Finalizados',
      'Mis Asistencias',
      'Favoritos',
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Explorar Eventos',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        elevation: 0,
        backgroundColor: ThemeService.cardBg(context),
      ),
      floatingActionButton: canCreate
          ? FloatingActionButton.extended(
              backgroundColor: ThemeService.primaryColor(context),
              onPressed: () async {
                final created = await Navigator.of(context).push(
                  _fastRoute(const CreateEventScreen()),
                );
                if (created == true) {
                  _loadEvents();
                }
              },
              icon: const Icon(Icons.add_rounded, color: Colors.white),
              label: const Text(
                'Crear Evento',
                style:
                    TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
              ),
            )
          : null,
      body: SafeArea(
        child: Column(
          children: [
            // Buscador
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
              child: Responsive.constrained(
                context,
                maxTabletWidth: 700,
                child: TextField(
                  controller: _searchController,
                  onChanged: (val) => setState(() => _searchQuery = val),
                  decoration: InputDecoration(
                    hintText: 'Buscar por título, artista o lugar...',
                    hintStyle: TextStyle(
                      fontSize: 13,
                      color: isDark
                          ? const Color(0xFF64748B)
                          : const Color(0xFF94A3B8),
                    ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: ThemeService.primaryColor(context),
                      size: 20,
                    ),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: isDark
                        ? ThemeService.cardBg(context)
                        : const Color(0xFFF8FAFC),
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(
                        color: isDark
                            ? ThemeService.cardBorder(context)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(
                        color: isDark
                            ? ThemeService.cardBorder(context)
                            : const Color(0xFFE2E8F0),
                      ),
                    ),
                  ),
                ),
              ),
            ),

            SizedBox(
              height: 32,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                itemCount: filterLabels.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (context, index) {
                  final selected = _tabController.index == index;
                  return GestureDetector(
                    onTap: () => _tabController.animateTo(index),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 11, vertical: 5),
                      decoration: BoxDecoration(
                        color: selected
                            ? ThemeService.primaryColor(context)
                            : (isDark
                                ? const Color(0xFF10251B)
                                : const Color(0xFFE9F0EC)),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        filterLabels[index],
                        style: TextStyle(
                          color: selected
                              ? Colors.white
                              : (isDark
                                  ? const Color(0xFFB8C8BF)
                                  : const Color(0xFF52635A)),
                          fontSize: 10.5,
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w600,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),

            // Contenido por pestañas
            Expanded(
              child: ValueListenableBuilder<List<EventModel>>(
                valueListenable: EventService.eventsNotifier,
                builder: (context, allEvents, _) {
                  if (_isLoading && allEvents.isEmpty) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  return TabBarView(
                    controller: _tabController,
                    children: List.generate(
                      5,
                      (index) => _buildEventList(
                        context,
                        _filterEvents(allEvents, index, currentUser),
                        currentUser,
                        index,
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEventList(BuildContext context, List<EventModel> events,
      UserModel? currentUser, int tabIndex) {
    if (events.isEmpty) {
      final isMyAttendanceTab = tabIndex == 3;
      final isFavoritesTab = tabIndex == 4;

      return RefreshIndicator(
        onRefresh: _loadEvents,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 70, horizontal: 24),
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: isMyAttendanceTab
                          ? const Color(0xFF16A34A).withValues(alpha: 0.12)
                          : ThemeService.primaryColor(context)
                              .withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isFavoritesTab
                          ? Icons.favorite_border_rounded
                          : (isMyAttendanceTab
                              ? Icons.verified_rounded
                              : Icons.event_busy_rounded),
                      size: 48,
                      color: isMyAttendanceTab
                          ? const Color(0xFF16A34A)
                          : ThemeService.primaryColor(context),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    isFavoritesTab
                        ? 'Aún no tienes eventos favoritos'
                        : (isMyAttendanceTab
                            ? 'Sin asistencias registradas'
                            : 'No se encontraron eventos'),
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _searchQuery.isNotEmpty
                        ? 'No hay eventos que coincidan con la búsqueda.'
                        : (isFavoritesTab
                            ? 'Guarda eventos con el corazón para encontrarlos aquí.'
                            : (isMyAttendanceTab
                            ? 'Aún no has registrado tu asistencia a ningún evento institucional. Cuando escanees el QR de un evento o seas acreditado, tu constancia aparecerá aquí.'
                                : 'No hay eventos disponibles en esta sección.')),
                    style: TextStyle(
                        color: ThemeService.subtextColor(context),
                        fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                  if (isMyAttendanceTab && _searchQuery.isEmpty) ...[
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: ThemeService.primaryColor(context),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                      ),
                      onPressed: () => _tabController.animateTo(1),
                      icon: const Icon(Icons.explore_outlined, size: 18),
                      label: const Text('Explorar Próximos Eventos',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 13)),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadEvents,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 90),
        itemCount: events.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          final event = events[index];
          return _buildEventCard(context, event, currentUser);
        },
      ),
    );
  }

  Widget _buildEventCard(
      BuildContext context, EventModel event, UserModel? currentUser) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final now = DateTime.now();
    final isCurrentlyActive = event.status != EventStatus.CANCELLED &&
        event.status != EventStatus.COMPLETED &&
        !now.isBefore(event.startDate) &&
        now.isBefore(event.endDate);
    final statusLabel = isCurrentlyActive
        ? 'En curso'
        : (event.status == EventStatus.CANCELLED ||
                event.status == EventStatus.COMPLETED ||
                !event.endDate.isAfter(now)
            ? 'Finalizado'
            : 'Próximo');
    final displayAttendees = event.attendees.length >= event.attendeesCount
        ? event.attendees.length
        : event.attendeesCount;

    return InkWell(
      onTap: () async {
        final result = await Navigator.of(context).push(
          _fastRoute(EventDetailScreen(event: event)),
        );
        if (result == true && mounted) {
          _loadEvents();
        }
      },
      borderRadius: BorderRadius.circular(18),
      child: Container(
        decoration: BoxDecoration(
          color: ThemeService.cardBg(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isCurrentlyActive
                ? const Color(0xFF16A34A).withValues(alpha: 0.55)
                : ThemeService.cardBorder(context),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.18 : 0.035),
              blurRadius: 16,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (event.imageUrl != null &&
                event.imageUrl!.trim().isNotEmpty) ...[
              SizedBox(
                height: 154,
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
                        height: 154,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    ),
                    Positioned(
                      left: 10,
                      top: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(
                          color: isCurrentlyActive
                              ? const Color(0xFF087D45).withValues(alpha: 0.94)
                              : Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.circle,
                                size: 6,
                                color: isCurrentlyActive
                                    ? const Color(0xFF8AF0B2)
                                    : const Color(0xFFCBD5D1)),
                            const SizedBox(width: 5),
                            Text(statusLabel,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      top: 3,
                      right: 3,
                      child: Material(
                        color: Colors.black.withValues(alpha: 0.55),
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: _favoriteEventIds.contains(event.id)
                              ? 'Quitar de favoritos'
                              : 'Agregar a favoritos',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _toggleFavorite(event),
                          icon: Icon(
                            _favoriteEventIds.contains(event.id)
                                ? Icons.bookmark_rounded
                                : Icons.bookmark_border_rounded,
                            color: _favoriteEventIds.contains(event.id)
                                ? const Color(0xFF22C55E)
                                : Colors.white,
                            size: 19,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ] else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 0),
                child: Row(
                  children: [
                    Text(statusLabel,
                        style: TextStyle(
                            color: isCurrentlyActive
                                ? const Color(0xFF16A34A)
                                : ThemeService.subtextColor(context),
                            fontSize: 11,
                            fontWeight: FontWeight.w700)),
                    const Spacer(),
                    IconButton(
                      tooltip: _favoriteEventIds.contains(event.id)
                          ? 'Quitar de favoritos'
                          : 'Agregar a favoritos',
                      onPressed: () => _toggleFavorite(event),
                      icon: Icon(
                        _favoriteEventIds.contains(event.id)
                            ? Icons.bookmark_rounded
                            : Icons.bookmark_border_rounded,
                        color: _favoriteEventIds.contains(event.id)
                            ? const Color(0xFF22C55E)
                            : ThemeService.subtextColor(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Título
                  Text(
                    event.title,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                      height: 1.25,
                      letterSpacing: -0.2,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),

                  if (event.description.trim().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      event.description,
                      style: TextStyle(
                        fontSize: 13,
                        color: ThemeService.subtextColor(context),
                        height: 1.3,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],

                  const SizedBox(height: 11),

                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF071710) : const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: const Color(0xFF16A34A).withValues(alpha: 0.18)),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            _eventInfoIcon(Icons.calendar_month_rounded),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(_formatDate(event.startDate), style: TextStyle(
                                    color: isDark ? Colors.white : const Color(0xFF10251A),
                                    fontSize: 12, fontWeight: FontWeight.w700)),
                                  const SizedBox(height: 2),
                                  Text('${_formatTime(event.startDate)} - ${_formatTime(event.endDate)} (Hora Perú)',
                                    style: TextStyle(color: ThemeService.subtextColor(context), fontSize: 10)),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 7),
                        Row(
                          children: [
                            _eventInfoIcon(Icons.location_on_outlined),
                            const SizedBox(width: 8),
                            Expanded(child: Text(event.location, maxLines: 2, overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: isDark ? Colors.white : const Color(0xFF10251A),
                                fontSize: 12, fontWeight: FontWeight.w700))),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Divider(
                      height: 1,
                      thickness: 1,
                      color: ThemeService.cardBorder(context)),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      if (event.attendees.isNotEmpty)
                        SizedBox(
                          width: (event.attendees.length.clamp(1, 3) * 15 + 5)
                              .toDouble(),
                          height: 23,
                          child: Stack(
                            children: [
                              for (var i = 0;
                                  i < event.attendees.length.clamp(0, 3);
                                  i++)
                                Positioned(
                                  left: i * 12,
                                  child: CircleAvatar(
                                    radius: 10,
                                    backgroundColor: const [
                                      Color(0xFF0D9488),
                                      Color(0xFF16A34A),
                                      Color(0xFF2563EB),
                                    ][i],
                                    child: Text(
                                      event.attendees[i].userName.isEmpty
                                          ? '?'
                                          : event.attendees[i].userName[0]
                                              .toUpperCase(),
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 9,
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      if (displayAttendees > 0) ...[
                        if (event.attendees.isNotEmpty)
                          const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            '$displayAttendees asistentes',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: ThemeService.primaryColor(context),
                            ),
                          ),
                        ),
                      ] else
                        const Spacer(),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () async {
                          final result = await Navigator.of(context).push(
                            _fastRoute(EventDetailScreen(event: event)),
                          );
                          if (result == true && mounted) _loadEvents();
                        },
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0DB978),
                          foregroundColor: const Color(0xFF062219),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 7),
                          minimumSize: const Size(0, 34),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(11)),
                          textStyle: const TextStyle(
                              fontSize: 11.5, fontWeight: FontWeight.w700),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Ver detalles'),
                            SizedBox(width: 3),
                            Icon(Icons.chevron_right_rounded, size: 16),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _eventInfoIcon(IconData icon) => Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: const Color(0xFF16A34A).withValues(alpha: 0.12),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: const Color(0xFF18A85B), size: 15),
      );
}
