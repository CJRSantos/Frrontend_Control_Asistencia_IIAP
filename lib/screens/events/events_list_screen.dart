import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/event_model.dart';
import '../../models/user_model.dart';
import '../../services/connectivity_service.dart';
import '../../services/event_service.dart';
import '../../services/storage_service.dart';
import '../../services/theme_service.dart';
import '../../services/wallpaper_service.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_cached_avatar.dart';
import '../../widgets/event_image_widget.dart';
import 'create_event_screen.dart';
import 'event_detail_screen.dart';

class EventsListScreen extends StatefulWidget {
  const EventsListScreen({super.key});

  @override
  State<EventsListScreen> createState() => _EventsListScreenState();
}

class _EventsListScreenState extends State<EventsListScreen>
    with TickerProviderStateMixin {
  static const List<String> _filterLabels = [
    'Todos',
    'Presencial',
    'Virtual',
    'Híbrido',
    'Favoritos',
    'Mis asistencias',
    'Próximos',
    'Finalizados',
  ];

  late TabController _tabController;
  late List<int> _filterIndices;
  final TextEditingController _searchController = TextEditingController();
  Timer? _clock;
  bool _isLoading = true;
  String _searchQuery = '';
  Set<String> _favoriteEventIds = {};

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
    _configureFilters();
    StorageService.currentUserNotifier.addListener(_onUserChanged);
    _loadEvents();
    _loadFavorites();
  }

  @override
  void dispose() {
    StorageService.currentUserNotifier.removeListener(_onUserChanged);
    _tabController.dispose();
    _clock?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  List<int> _availableFilters() => [
        for (var index = 0; index < _filterLabels.length; index++)
          if (index != 4 || StorageService.currentUser?.role == UserRole.USER)
            index,
      ];

  void _configureFilters() {
    _filterIndices = _availableFilters();
    _tabController = TabController(length: _filterIndices.length, vsync: this)
      ..addListener(() {
        if (mounted) setState(() {});
      });
  }

  void _onUserChanged() {
    if (_availableFilters().length != _filterIndices.length) {
      setState(() {
        _tabController.dispose();
        _configureFilters();
      });
    }
    _loadFavorites();
  }

  Future<void> _loadEvents() async {
    setState(() => _isLoading = true);
    try {
      await EventService.getEvents(forceRefresh: true);
    } catch (_) {}
    if (mounted) setState(() => _isLoading = false);
  }

  String get _favoritesKey =>
      'favorite_events_${StorageService.currentUser?.id ?? 'guest'}';

  Future<void> _loadFavorites() async {
    if (StorageService.currentUser?.role != UserRole.USER) return;
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() => _favoriteEventIds =
        (prefs.getStringList(_favoritesKey) ?? const <String>[]).toSet());
  }

  Future<void> _toggleFavorite(EventModel event) async {
    if (StorageService.currentUser?.role != UserRole.USER) return;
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

  Color _cardBg(BuildContext context) {
    final hasWallpaper = WallpaperService.currentWallpaper.hasWallpaper;
    return hasWallpaper
        ? ThemeService.cardBg(context).withValues(alpha: 0.85)
        : ThemeService.cardBg(context);
  }

  Color _cardBorder(BuildContext context) {
    return ThemeService.cardBorder(context);
  }

  String _formatDate(DateTime date) {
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
      'dic'
    ];
    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }

  String _formatTime(DateTime date) {
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  String _getCreatorLabel(EventModel event) {
    final creator = event.createdByName.trim();
    if (creator.isNotEmpty) return 'Creado por $creator';
    return 'Evento institucional';
  }

  String _detectModality(EventModel event) =>
      event.modality?.label ?? 'Sin modalidad';

  IconData _modalityIcon(String modality) {
    switch (modality) {
      case 'Sin modalidad':
        return Icons.help_outline;
      case 'Virtual':
        return Icons.videocam_outlined;
      case 'Híbrido':
        return Icons.hub_outlined;
      default:
        return Icons.location_on_outlined;
    }
  }

  List<EventModel> _filterEvents(
      List<EventModel> allEvents, int tabIndex, UserModel? currentUser) {
    final query = _searchQuery.toLowerCase().trim();
    final now = DateTime.now();

    return allEvents.where((e) {
      if (e.id.isEmpty || e.id.startsWith('evt_seed_')) return false;
      if (e.pendingCreation && e.createdById != currentUser?.id) return false;
      if (currentUser?.role == UserRole.GESTOR_EVENTO &&
          !e.canUserManageEvent(currentUser!.id, currentUser.role.name)) {
        return false;
      }
      final creatorName = e.createdByName.trim().toLowerCase();
      final matchesQuery = query.isEmpty ||
          e.title.toLowerCase().contains(query) ||
          e.location.toLowerCase().contains(query) ||
          e.description.toLowerCase().contains(query) ||
          creatorName.contains(query);

      if (!matchesQuery) return false;

      final isFinished = e.status == EventStatus.CANCELLED ||
          e.status == EventStatus.COMPLETED ||
          !e.endDate.isAfter(now);
      final modality = _detectModality(e);

      switch (tabIndex) {
        case 1: // Presencial
          return modality == 'Presencial';
        case 2: // Virtual
          return modality == 'Virtual';
        case 3: // Híbrido
          return modality == 'Híbrido';
        case 4: // Favoritos
          return _favoriteEventIds.contains(e.id);
        case 5: // Mis asistencias
          return currentUser != null && e.isUserModelRegistered(currentUser);
        case 6: // Próximos
          return !isFinished && e.startDate.isAfter(now);
        case 7: // Finalizados
          return isFinished;
        default: // Todos
          return true;
      }
    }).toList();
  }

  Widget _buildTopUserHeader(
      BuildContext context, UserModel? user, Color primaryColor) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const darkSlate = Color(0xFF0F172A);
    final name = user?.fullName ?? 'Colaborador';
    final position = user?.role == UserRole.GESTOR_EVENTO
        ? 'Gestor de Eventos'
        : user?.position?.isNotEmpty == true
            ? user!.position!
            : (user?.role.displayName ?? 'Colaborador');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      decoration: BoxDecoration(
        color: _cardBg(context),
        border: Border(bottom: BorderSide(color: _cardBorder(context))),
      ),
      child: Row(
        children: [
          AppCachedAvatar(
            imageUrl: user?.photoUrl,
            name: name,
            size: 44,
            backgroundColor: primaryColor,
            textColor: Colors.white,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 20),
                  child: Text(
                    name,
                    style: TextStyle(
                      color: isDark ? Colors.white : darkSlate,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  position,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          Builder(builder: (context) {
            final online = ConnectivityService.isOnline &&
                EventService.eventsServerConfirmedNotifier.value == true;
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
              decoration: BoxDecoration(
                color:
                    online ? const Color(0xFFD2F3E2) : const Color(0xFFFCE2E2),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.circle,
                    size: 8,
                    color: online ? const Color(0xFF18794E) : Colors.red,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    online
                        ? 'En línea'
                        : !ConnectivityService.isOnline
                            ? 'Sin conexión'
                            : _isLoading
                                ? 'Consultando'
                                : 'Sin confirmar',
                    style: TextStyle(
                      color: online
                          ? const Color(0xFF155D42)
                          : Colors.red.shade800,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        EventService.eventsServerConfirmedNotifier,
        ConnectivityService.isOnlineNotifier,
        ThemeService.themeModeNotifier,
        ThemeService.accentColorNotifier,
        WallpaperService.wallpaperNotifier,
      ]),
      builder: (context, _) {
        final theme = Theme.of(context);
        final isDark = theme.brightness == Brightness.dark;
        final hasWallpaper = WallpaperService.currentWallpaper.hasWallpaper;
        final primaryColor = ThemeService.primaryColor(context);
        const darkSlate = Color(0xFF0F172A);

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
              floatingActionButton: canCreate
                  ? FloatingActionButton.extended(
                      backgroundColor: primaryColor,
                      onPressed: () async {
                        final created = await Navigator.of(context).push(
                          _fastRoute(const CreateEventScreen()),
                        );
                        if (created is EventModel && mounted) {
                          _loadEvents();
                        }
                      },
                      icon: const Icon(Icons.add_rounded, color: Colors.white),
                      label: const Text(
                        'Crear Evento',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                    )
                  : null,
              body: SafeArea(
                top: true,
                bottom: false,
                child: ValueListenableBuilder<List<EventModel>>(
                  valueListenable: EventService.eventsNotifier,
                  builder: (context, allEvents, _) {
                    final confirmed =
                        EventService.eventsServerConfirmedNotifier.value ==
                            true;
                    final manager = currentUser?.role == UserRole.GESTOR_EVENTO;
                    final currentEvents = _filterEvents(allEvents,
                        _filterIndices[_tabController.index], currentUser);

                    return Column(
                      children: [
                        // 1. HEADER SUPERIOR DE USUARIO (Igual que Perfil e Historial)
                        _buildTopUserHeader(context, currentUser, primaryColor),

                        if ((!confirmed || !ConnectivityService.isOnline) &&
                            allEvents.isNotEmpty)
                          const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text('Mostrando datos guardados',
                                  style: TextStyle(fontSize: 12))),
                        // Contador, buscador y filtros.
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
                          child: Responsive.constrained(
                            context,
                            maxTabletWidth: 720,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    if (manager)
                                      const Expanded(
                                          child: Text('Mis eventos',
                                              style: TextStyle(
                                                  fontSize: 18,
                                                  fontWeight:
                                                      FontWeight.bold))),
                                    Text(
                                      !confirmed && currentEvents.isEmpty
                                          ? '—'
                                          : '${currentEvents.length} ${currentEvents.length == 1 ? 'evento' : 'eventos'}',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                        color: isDark
                                            ? const Color(0xFF94A3B8)
                                            : const Color(0xFF475569),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),

                                // Buscador pill (igual al mockup)
                                TextField(
                                  controller: _searchController,
                                  onChanged: (val) =>
                                      setState(() => _searchQuery = val),
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: isDark ? Colors.white : darkSlate,
                                  ),
                                  decoration: InputDecoration(
                                    hintText:
                                        'Buscar por nombre, creador o lugar...',
                                    hintStyle: TextStyle(
                                      fontSize: 12.5,
                                      color: isDark
                                          ? const Color(0xFF94A3B8)
                                          : const Color(0xFF475569),
                                    ),
                                    prefixIcon: Icon(
                                      Icons.search_rounded,
                                      color: isDark
                                          ? const Color(0xFF94A3B8)
                                          : const Color(0xFF64748B),
                                      size: 19,
                                    ),
                                    suffixIcon: _searchQuery.isNotEmpty
                                        ? IconButton(
                                            icon: const Icon(
                                                Icons.clear_rounded,
                                                size: 17),
                                            onPressed: () {
                                              _searchController.clear();
                                              setState(() => _searchQuery = '');
                                            },
                                          )
                                        : null,
                                    filled: true,
                                    fillColor: _cardBg(context),
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 16, vertical: 11),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(24),
                                      borderSide: BorderSide(
                                          color: _cardBorder(context)),
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(24),
                                      borderSide: BorderSide(
                                          color: _cardBorder(context)),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(24),
                                      borderSide: BorderSide(
                                          color: primaryColor, width: 1.4),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                              ],
                            ),
                          ),
                        ),

                        // 3. PÍLDORAS DE FILTRO HORIZONTALES
                        SizedBox(
                          height: 34,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            itemCount: _filterIndices.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(width: 8),
                            itemBuilder: (context, index) {
                              final selected = _tabController.index == index;
                              return InkWell(
                                borderRadius: BorderRadius.circular(20),
                                onTap: () => _tabController.animateTo(index),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 15, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? primaryColor
                                        : (isDark
                                            ? ThemeService.containerColor(
                                                    context)
                                                .withValues(alpha: 0.35)
                                            : const Color(0xFFF1F4F4)),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: selected
                                          ? primaryColor
                                          : _cardBorder(context)
                                              .withValues(alpha: 0.5),
                                    ),
                                  ),
                                  child: Text(
                                    _filterLabels[_filterIndices[index]],
                                    style: TextStyle(
                                      color: selected
                                          ? (primaryColor.computeLuminance() >
                                                  0.52
                                              ? const Color(0xFF102027)
                                              : Colors.white)
                                          : (isDark
                                              ? const Color(0xFFCBD5E1)
                                              : const Color(0xFF334155)),
                                      fontSize: 12,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 10),

                        // 4. CONTENIDO POR PESTAÑAS
                        Expanded(
                          child: _isLoading && allEvents.isEmpty
                              ? Center(
                                  child: CircularProgressIndicator(
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                        primaryColor),
                                  ),
                                )
                              : TabBarView(
                                  controller: _tabController,
                                  children: List.generate(
                                    _filterIndices.length,
                                    (index) => _buildEventList(
                                      context,
                                      _filterEvents(allEvents,
                                          _filterIndices[index], currentUser),
                                      currentUser,
                                      _filterIndices[index],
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

  Widget _buildEventList(BuildContext context, List<EventModel> events,
      UserModel? currentUser, int tabIndex) {
    final primaryColor = ThemeService.primaryColor(context);

    if (events.isEmpty) {
      final unconfirmed =
          EventService.eventsServerConfirmedNotifier.value != true;
      final noAssignments = currentUser?.role == UserRole.GESTOR_EVENTO &&
          tabIndex == 0 &&
          _searchQuery.isEmpty;
      final isFavoritesTab = tabIndex == 4;
      final isMyAttendanceTab = tabIndex == 5;

      return RefreshIndicator(
        onRefresh: _loadEvents,
        color: primaryColor,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 64, horizontal: 24),
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: primaryColor.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isFavoritesTab
                          ? Icons.favorite_border_rounded
                          : (isMyAttendanceTab
                              ? Icons.verified_outlined
                              : Icons.event_busy_rounded),
                      size: 44,
                      color: primaryColor,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    unconfirmed
                        ? 'Agenda sin confirmar'
                        : noAssignments
                            ? 'Aún no tienes eventos asignados'
                            : isFavoritesTab
                                ? 'Aún no tienes eventos favoritos'
                                : (isMyAttendanceTab
                                    ? 'Sin asistencias registradas'
                                    : 'No se encontraron eventos'),
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    unconfirmed
                        ? 'No se pudo consultar la agenda. Desliza para reintentar.'
                        : noAssignments
                            ? 'Aquí aparecerán los eventos que te asigne el administrador y los que crees.'
                            : _searchQuery.isNotEmpty
                                ? 'No hay eventos que coincidan con la búsqueda.'
                                : (isFavoritesTab
                                    ? 'Toca el corazón en un evento para guardarlo aquí.'
                                    : (isMyAttendanceTab
                                        ? 'Aún no has registrado tu asistencia a ningún evento institucional. Cuando escanees el QR de un evento o seas acreditado, tu constancia aparecerá aquí.'
                                        : 'No hay eventos disponibles en esta categoría.')),
                    style: TextStyle(
                        color: ThemeService.subtextColor(context),
                        fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                  if (!unconfirmed &&
                      isMyAttendanceTab &&
                      _searchQuery.isEmpty) ...[
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryColor,
                        foregroundColor: ThemeService.onColor(primaryColor),
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 10),
                      ),
                      onPressed: () =>
                          _tabController.animateTo(_filterIndices.indexOf(6)),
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
      color: primaryColor,
      child: Responsive.constrained(
        context,
        maxTabletWidth: 720,
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 90),
          itemCount: events.length,
          separatorBuilder: (_, __) => const SizedBox(height: 14),
          itemBuilder: (context, index) {
            final event = events[index];
            return _buildEventCard(context, event, currentUser);
          },
        ),
      ),
    );
  }

  Widget _buildEventCard(
      BuildContext context, EventModel event, UserModel? currentUser) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primaryColor = ThemeService.primaryColor(context);
    const darkSlate = Color(0xFF0F172A);

    final now = DateTime.now();
    final isFinished = event.status == EventStatus.CANCELLED ||
        event.status == EventStatus.COMPLETED ||
        !event.endDate.isAfter(now);
    final isCurrentlyActive = !isFinished && !now.isBefore(event.startDate);

    final statusLabel = event.pendingCreation
        ? 'Pendiente'
        : event.status == EventStatus.CANCELLED
            ? 'Cancelado'
            : isCurrentlyActive
                ? 'En curso'
                : (isFinished ? 'Finalizado' : 'Próximo');

    final modality = _detectModality(event);
    final isFavorite = _favoriteEventIds.contains(event.id);
    final hasImage =
        event.imageUrl != null && event.imageUrl!.trim().isNotEmpty;

    final mutedText =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final bodyText = isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155);

    final Color statusBadgeBg = isCurrentlyActive
        ? primaryColor
        : (isFinished
            ? (isDark ? const Color(0xFF27343A) : const Color(0xFFF1F5F9))
            : primaryColor.withValues(alpha: 0.92));
    final Color statusBadgeFg = isFinished
        ? (isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155))
        : (primaryColor.computeLuminance() > 0.52
            ? const Color(0xFF102027)
            : Colors.white);

    return InkWell(
      onTap: () async {
        final result = await Navigator.of(context).push(
          _fastRoute(EventDetailScreen(event: event)),
        );
        await _loadFavorites();
        if (result == true && mounted) {
          _loadEvents();
        }
      },
      borderRadius: BorderRadius.circular(20),
      child: Container(
        decoration: BoxDecoration(
          color: _cardBg(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: _cardBorder(context), width: 1.1),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.16 : 0.03),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // IMAGEN SUPERIOR CON BADGES (Estado + Modalidad) Y CORAZÓN DE FAVORITO
            if (hasImage)
              SizedBox(
                height: 158,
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
                        height: 158,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    ),
                    Positioned(
                      left: 12,
                      top: 12,
                      right: currentUser?.role == UserRole.USER ? 52 : 12,
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: statusBadgeBg,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isCurrentlyActive) ...[
                                  const Icon(Icons.circle,
                                      size: 6, color: Color(0xFF6EE7B7)),
                                  const SizedBox(width: 5),
                                ],
                                Text(
                                  statusLabel,
                                  style: TextStyle(
                                    color: statusBadgeFg,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF172127)
                                      .withValues(alpha: 0.92)
                                  : Colors.white.withValues(alpha: 0.94),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              modality,
                              style: TextStyle(
                                color: isDark ? Colors.white : darkSlate,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (currentUser?.role == UserRole.USER)
                      Positioned(
                        top: 10,
                        right: 10,
                        child: Material(
                          color: isDark
                              ? const Color(0xFF172127).withValues(alpha: 0.9)
                              : Colors.white.withValues(alpha: 0.95),
                          shape: const CircleBorder(),
                          elevation: 1,
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => _toggleFavorite(event),
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Icon(
                                isFavorite
                                    ? Icons.favorite_rounded
                                    : Icons.favorite_border_rounded,
                                color: isFavorite
                                    ? const Color(0xFFEF4444)
                                    : (isDark
                                        ? const Color(0xFFCBD5E1)
                                        : const Color(0xFF334155)),
                                size: 18,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 14, 0),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: statusBadgeBg,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isCurrentlyActive) ...[
                            const Icon(Icons.circle,
                                size: 6, color: Color(0xFF6EE7B7)),
                            const SizedBox(width: 5),
                          ],
                          Text(
                            statusLabel,
                            style: TextStyle(
                              color: statusBadgeFg,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF1E293B)
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        modality,
                        style: TextStyle(
                          color: isDark ? Colors.white : darkSlate,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (currentUser?.role == UserRole.USER)
                      InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => _toggleFavorite(event),
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Icon(
                            isFavorite
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            color: isFavorite
                                ? const Color(0xFFEF4444)
                                : mutedText,
                            size: 19,
                          ),
                        ),
                      ),
                  ],
                ),
              ),

            // CUERPO DE LA TARJETA
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    event.title,
                    style: TextStyle(
                      fontSize: 17.5,
                      fontWeight: FontWeight.w800,
                      color: isDark ? Colors.white : darkSlate,
                      height: 1.22,
                      letterSpacing: -0.2,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),

                  // Creado por [Nombre] (igual al diseño)
                  Row(
                    children: [
                      Icon(Icons.person_outline_rounded,
                          size: 14, color: mutedText),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _getCreatorLabel(event),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: mutedText,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Fila Fecha + Hora
                  Row(
                    children: [
                      Icon(Icons.calendar_today_outlined,
                          size: 14, color: primaryColor),
                      const SizedBox(width: 6),
                      Text(
                        _formatDate(event.startDate),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: bodyText,
                        ),
                      ),
                      const SizedBox(width: 18),
                      Icon(Icons.schedule_rounded,
                          size: 14, color: primaryColor),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          DateUtils.isSameDay(event.startDate, event.endDate)
                              ? '${_formatTime(event.startDate)} - ${_formatTime(event.endDate)}'
                              : '${_formatTime(event.startDate)} – ${_formatDate(event.endDate)}, ${_formatTime(event.endDate)}',
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: bodyText,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Fila Lugar con ícono según modalidad
                  Row(
                    children: [
                      Icon(_modalityIcon(modality),
                          size: 15, color: primaryColor),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          event.location.trim().isEmpty
                              ? 'Ubicación no informada'
                              : event.location,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: bodyText,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  if (currentUser?.role == UserRole.GESTOR_EVENTO) ...[
                    Wrap(spacing: 10, runSpacing: 4, children: [
                      Text(
                          event.assignedTo(currentUser!.id)
                              ? 'Asignado'
                              : 'Creado por ti',
                          style: TextStyle(fontSize: 12, color: mutedText)),
                      if (event.requiresAttendance)
                        Text(
                            '${event.confirmedAttendeesCount} ${event.confirmedAttendeesCount == 1 ? 'asistente' : 'asistentes'}',
                            style: TextStyle(fontSize: 12, color: bodyText)),
                      if (event.attendees.any((a) => a.pendingSync))
                        const Text('Registros por sincronizar',
                            style: TextStyle(fontSize: 12)),
                    ]),
                    const SizedBox(height: 12),
                  ],
                  // Botón ancho completo tipo Stadium ("Ver detalles ->")
                  SizedBox(
                    width: double.infinity,
                    height: 42,
                    child: isFinished
                        ? OutlinedButton(
                            onPressed: () async {
                              final result = await Navigator.of(context).push(
                                _fastRoute(EventDetailScreen(event: event)),
                              );
                              await _loadFavorites();
                              if (result == true && mounted) _loadEvents();
                            },
                            style: OutlinedButton.styleFrom(
                              foregroundColor: primaryColor,
                              side: BorderSide(color: _cardBorder(context)),
                              shape: const StadiumBorder(),
                            ),
                            child: const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  'Ver detalles',
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700),
                                ),
                                SizedBox(width: 6),
                                Icon(Icons.arrow_forward_rounded, size: 16),
                              ],
                            ),
                          )
                        : FilledButton(
                            onPressed: () async {
                              final result = await Navigator.of(context).push(
                                _fastRoute(EventDetailScreen(event: event)),
                              );
                              await _loadFavorites();
                              if (result == true && mounted) _loadEvents();
                            },
                            style: FilledButton.styleFrom(
                              backgroundColor: primaryColor,
                              foregroundColor:
                                  primaryColor.computeLuminance() > 0.52
                                      ? const Color(0xFF102027)
                                      : Colors.white,
                              shape: const StadiumBorder(),
                            ),
                            child: const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  'Ver detalles',
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700),
                                ),
                                SizedBox(width: 6),
                                Icon(Icons.arrow_forward_rounded, size: 16),
                              ],
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
