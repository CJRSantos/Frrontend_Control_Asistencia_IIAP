import '../../widgets/app_snack_bar.dart';
import 'package:flutter/material.dart';
import '../../widgets/dashboard_user_header.dart';

import '../../models/user_model.dart';
import '../../models/event_model.dart';
import '../../services/api_client.dart';
import '../../services/event_service.dart';
import '../../services/storage_service.dart';
import '../../services/theme_service.dart';
import '../../services/users_service.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_cached_avatar.dart';

enum _ManagerFilter { all, managers, unassigned }

class EventManagersTab extends StatefulWidget {
  const EventManagersTab({super.key});

  @override
  State<EventManagersTab> createState() => _EventManagersTabState();
}

class _EventManagersTabState extends State<EventManagersTab> {
  final TextEditingController _searchController = TextEditingController();
  List<UserModel> _users = [];
  _ManagerFilter _filter = _ManagerFilter.all;
  String _query = '';
  String? _selectedId;
  String? _loadError;
  bool _loading = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool get _canManageManagers {
    final user = StorageService.currentUser;
    return user?.role == UserRole.ADMIN_EVENTO || user?.isAdmin == true;
  }

  Future<void> _loadUsers({bool silent = false}) async {
    if (_loading || (_saving && !silent)) return;
    final operatorId = StorageService.currentUser?.id;
    if (!silent) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      final directory = await UsersService.findAll();
      if (!mounted || StorageService.currentUser?.id != operatorId) return;
      final users = directory
          .where((user) =>
              user.id.isNotEmpty &&
              user.id != operatorId &&
              user.isActive &&
              (user.role == UserRole.USER ||
                  user.role == UserRole.GESTOR_EVENTO))
          .toList()
        ..sort((a, b) =>
            a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()));
      setState(() {
        _users = users;
        _loadError = null;
        if (!_users.any(
            (user) => user.id == _selectedId && user.role == UserRole.USER)) {
          _selectedId = null;
        }
      });
    } catch (error) {
      if (!mounted) return;
      if (!silent || _users.isEmpty) {
        setState(() {
          _loadError = error is ApiException
              ? error.message
              : 'No se pudo cargar la lista de gestores.';
        });
      }
    } finally {
      if (!silent && mounted) setState(() => _loading = false);
    }
  }

  Future<void> _assign(UserModel target) async {
    final operator = StorageService.currentUser;
    if (_saving || _loading || !_canManageManagers) return;
    setState(() => _saving = true);
    var assigned = false;
    try {
      final saved =
          await UsersService.assignRole(target.id, UserRole.GESTOR_EVENTO);
      if (!mounted || StorageService.currentUser?.id != operator?.id) return;
      if (saved.id != target.id || saved.role != UserRole.GESTOR_EVENTO) {
        throw StateError('El servidor no confirmó la asignación.');
      }
      assigned = true;
      setState(() {
        _users = [
          for (final user in _users)
            user.id == saved.id ? user.copyWith(role: saved.role) : user,
        ];
        _selectedId = null;
      });
      _showMessage('${target.fullName} ahora es gestor de eventos.');
    } catch (error) {
      if (!mounted) return;
      _showMessage(error is ApiException
          ? error.message
          : 'No se pudo confirmar la asignación. Actualiza la lista antes de reintentar.');
    } finally {
      if (mounted) {
        setState(() => _saving = false);
        if (StorageService.currentUser?.id == operator?.id) {
          await _loadUsers(silent: assigned || _users.isNotEmpty);
        }
      }
    }
  }

  Future<void> _revoke(UserModel target) async {
    final operator = StorageService.currentUser;
    if (_saving || _loading || !_canManageManagers) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Quitar gestor de eventos'),
        content: Text(
            '¿Deseas quitar el rol de gestor de eventos a ${target.fullName}? Volverá a ser colaborador.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Sí, quitar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    var revoked = false;
    try {
      final saved = await UsersService.assignRole(target.id, UserRole.USER);
      if (!mounted || StorageService.currentUser?.id != operator?.id) return;
      if (saved.id != target.id || saved.role != UserRole.USER) {
        throw StateError('El servidor no confirmó el cambio de rol.');
      }
      revoked = true;
      setState(() {
        _users = [
          for (final user in _users)
            user.id == saved.id ? user.copyWith(role: saved.role) : user,
        ];
      });
      _showMessage('${target.fullName} volvió a ser colaborador.');
    } catch (error) {
      if (!mounted) return;
      _showMessage(error is ApiException
          ? error.message
          : 'No se pudo quitar el rol. Actualiza la lista antes de reintentar.');
    } finally {
      if (mounted) {
        setState(() => _saving = false);
        if (StorageService.currentUser?.id == operator?.id) {
          await _loadUsers(silent: revoked || _users.isNotEmpty);
        }
      }
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(AppSnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final accent = ThemeService.primaryColor(context);
    final surface = ThemeService.cardBg(context);
    final border = ThemeService.cardBorder(context);
    final tint = ThemeService.containerColor(context).withValues(alpha: 0.55);
    final colors = Theme.of(context).colorScheme;
    final managers =
        _users.where((user) => user.role == UserRole.GESTOR_EVENTO).length;
    final unassigned = _users.length - managers;
    final showHeaderCount = !_loading && _loadError == null;
    final visible = _users.where((user) {
      final manager = user.role == UserRole.GESTOR_EVENTO;
      final matchesRole = switch (_filter) {
        _ManagerFilter.all => true,
        _ManagerFilter.managers => manager,
        _ManagerFilter.unassigned => !manager,
      };
      final searchable = [
        user.fullName,
        user.position ?? '',
        user.officeLocation ?? '',
        user.email,
        user.documentNumber ?? '',
      ].join(' ').toLowerCase();
      return matchesRole && searchable.contains(_query);
    }).toList();
    final selected = visible
        .where((user) => user.id == _selectedId && user.role == UserRole.USER)
        .firstOrNull;

    if (!_canManageManagers) {
      return const Center(
          child: Text('Esta pestaña es para el Admin de eventos.'));
    }

    return Scaffold(
      backgroundColor: ThemeService.scaffoldBg(context),
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _loadUsers,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              Responsive.constrained(
                context,
                maxTabletWidth: 640,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (StorageService.currentUser case final user?)
                      DashboardUserHeader(user: user),
                    const SizedBox(height: 14),
                    if (showHeaderCount)
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: Chip(
                          label: Text(managers == 1
                              ? '1 gestor'
                              : '$managers gestores'),
                        ),
                      ),
                    _card(
                      color: tint,
                      border: border,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CircleAvatar(
                            backgroundColor: surface,
                            child: Icon(Icons.admin_panel_settings_outlined,
                                color: accent),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Rol: Gestor de eventos',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 16)),
                                SizedBox(height: 4),
                                Text(
                                    'Podrá crear eventos, generar códigos QR y revisar la asistencia.'),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _searchController,
                      enabled: !_saving,
                      onChanged: (value) => setState(() {
                        _query = value.trim().toLowerCase();
                        _selectedId = null;
                      }),
                      decoration: InputDecoration(
                        hintText: 'Buscar usuario por nombre, correo o área…',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _query.isNotEmpty
                            ? IconButton(
                                tooltip: 'Limpiar búsqueda',
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() {
                                    _query = '';
                                    _selectedId = null;
                                  });
                                },
                                icon: const Icon(Icons.close_rounded),
                              )
                            : null,
                        filled: true,
                        fillColor: surface,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24)),
                        enabledBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: border),
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final (filter, label) in [
                          (_ManagerFilter.all, 'Todos (${_users.length})'),
                          (_ManagerFilter.managers, 'Gestores ($managers)'),
                          (
                            _ManagerFilter.unassigned,
                            'Sin asignar ($unassigned)'
                          ),
                        ])
                          ChoiceChip(
                            label: Text(label),
                            selected: _filter == filter,
                            onSelected: _saving
                                ? null
                                : (_) => setState(() {
                                      _filter = filter;
                                      _selectedId = null;
                                    }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (_loading) const LinearProgressIndicator(),
                    if (_loadError case final message?)
                      Column(
                        children: [
                          Text(message, textAlign: TextAlign.center),
                          TextButton(
                              onPressed: _loadUsers,
                              child: const Text('Reintentar')),
                        ],
                      ),
                    if (visible.isEmpty && !_loading && _loadError == null)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('No hay usuarios para mostrar.',
                            textAlign: TextAlign.center),
                      ),
                    if (visible.isNotEmpty) ...[
                      Text(
                        selected == null
                            ? 'Selecciona un usuario'
                            : '1 usuario seleccionado',
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 8),
                      for (final user in visible)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _userCard(
                              user, surface, border, accent, tint, colors),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: Responsive.constrained(
            context,
            maxTabletWidth: 640,
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: selected == null ||
                        _saving ||
                        _loading ||
                        _loadError != null
                    ? null
                    : () => _assign(selected),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                icon: _saving
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.person_add_alt_1_outlined),
                label: Text(
                    _saving ? 'Asignando…' : 'Asignar como gestor de eventos'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _userCard(UserModel user, Color surface, Color border, Color accent,
      Color tint, ColorScheme colors) {
    final manager = user.role == UserRole.GESTOR_EVENTO;
    final selected = _selectedId == user.id;
    final canSelect = !manager && !_saving && !_loading && _loadError == null;
    final details = [
      if (user.office.isNotEmpty) user.office,
      if (user.officeLocation case final location? when location.isNotEmpty)
        location,
    ];
    final subtitle = details.isEmpty ? user.email : details.join(' · ');
    return Semantics(
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: canSelect
            ? () => setState(() => _selectedId = selected ? null : user.id)
            : null,
        child: _card(
          color: selected ? tint : surface,
          border: selected ? accent : border,
          child: Row(
            children: [
              AppCachedAvatar(
                  imageUrl: user.photoUrl, name: user.fullName, size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(user.fullName,
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 16)),
                    if (subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    const SizedBox(height: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: manager ? colors.primaryContainer : tint,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        manager ? 'Gestor de eventos' : 'Colaborador',
                        style: TextStyle(
                          color: manager
                              ? colors.onPrimaryContainer
                              : colors.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (manager)
                Column(children: [
                  TextButton(
                    onPressed: _saving || _loading || _loadError != null
                        ? null
                        : () => showModalBottomSheet<void>(
                            context: context,
                            isScrollControlled: true,
                            useSafeArea: true,
                            showDragHandle: true,
                            builder: (_) => _EventAssignments(manager: user)),
                    child: const Text('Eventos'),
                  ),
                  TextButton(
                    onPressed: _saving || _loading || _loadError != null
                        ? null
                        : () => _revoke(user),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: colors.error,
                    ),
                    child: const Text('Quitar'),
                  ),
                ])
              else
                Icon(
                    selected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    size: 21,
                    color: selected ? accent : colors.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card(
      {required Color color, required Color border, required Widget child}) {
    return Ink(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(18),
      ),
      child: child,
    );
  }
}

class _EventAssignments extends StatefulWidget {
  final UserModel manager;
  const _EventAssignments({required this.manager});

  @override
  State<_EventAssignments> createState() => _EventAssignmentsState();
}

class _EventAssignmentsState extends State<_EventAssignments> {
  bool busy = true;
  String? error;

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await EventService.getEvents(forceRefresh: true);
      if (EventService.eventsServerConfirmedNotifier.value != true) {
        throw StateError('Agenda sin confirmar');
      }
    } catch (_) {
      error = 'No se pudo consultar la agenda del servidor.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> change(EventModel event, bool assigned) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await EventService.setManagerAssignment(event.id, widget.manager.id,
          assigned: assigned);
    } catch (e) {
      error = e is ApiException ? e.message : 'No se pudo confirmar el cambio.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
        heightFactor: .76,
        child: SafeArea(
          child: Column(children: [
            ListTile(
                title: const Text('Eventos asignados'),
                subtitle: Text(widget.manager.fullName),
                trailing: IconButton(
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close))),
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              ListTile(
                  title: Text(error!),
                  trailing: TextButton(
                      onPressed: refresh, child: const Text('Reintentar'))),
            Expanded(
                child: ValueListenableBuilder<List<EventModel>>(
              valueListenable: EventService.eventsNotifier,
              builder: (context, events, _) {
                final now = DateTime.now();
                final available = events
                    .where((e) =>
                        e.assignedTo(widget.manager.id) ||
                        (!e.pendingCreation &&
                            e.status != EventStatus.CANCELLED &&
                            e.status != EventStatus.COMPLETED &&
                            e.endDate.isAfter(now)))
                    .toList();
                if (available.isEmpty) {
                  if (busy || error != null) return const SizedBox.shrink();
                  return const Center(
                      child: Text('No hay eventos vigentes para asignar.'));
                }
                return ListView.builder(
                    itemCount: available.length,
                    itemBuilder: (context, index) {
                      final e = available[index];
                      final assigned = e.assignedTo(widget.manager.id);
                      return SwitchListTile(
                        value: assigned,
                        title: Text(e.title),
                        subtitle: Text(MaterialLocalizations.of(context)
                            .formatMediumDate(e.startDate)),
                        onChanged: busy || error != null
                            ? null
                            : (value) => change(e, value),
                      );
                    });
              },
            )),
          ]),
        ));
  }
}
