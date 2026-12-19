import '../../utils/normalize_search.dart';
import 'package:flutter/material.dart';

import '../../models/user_model.dart';
import '../../services/api_client.dart';
import '../../services/storage_service.dart';
import '../../services/theme_service.dart';
import '../../services/users_service.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_cached_avatar.dart';
import '../../widgets/dashboard_user_header.dart';

const _roles = {
  UserRole.USER: 'Colaborador',
  UserRole.SUPERVISOR: 'Supervisor',
  UserRole.ADMIN_EVENTO: 'Admin Eventos',
  UserRole.ADMIN: 'Admin General',
  UserRole.GESTOR_EVENTO: 'Gestor Evento',
  UserRole.SUPERADMIN: 'Super Admin',
};

String _message(Object error) => error is ApiException
    ? error.message
    : 'No se pudo completar la operación. Revisa la conexión e inténtalo de nuevo.';

class UsersTab extends StatefulWidget {
  const UsersTab({super.key});
  @override
  State<UsersTab> createState() => _UsersTabState();
}

class _UsersTabState extends State<UsersTab> {
  final _search = TextEditingController();
  List<UserModel> _users = [];
  UserRole? _filter;
  String? _error, _saving;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading ||
        _saving != null ||
        StorageService.currentUser?.isAdmin != true) {
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final users = await UsersService.findAll();
      if (mounted) setState(() => _users = users);
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _assign(UserModel user, UserRole? role) async {
    if (role == null || role == user.assignedRole || _saving != null || _loading) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(
            '¿Cambiar el rol de ${user.fullName} de ${_roles[user.assignedRole] ?? 'sin asignar'} a ${_roles[role]}?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Cambiar rol')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = user.id);
    try {
      final saved = await UsersService.assignRole(user.id, role);
      if (saved.id != user.id || saved.assignedRole != role) {
        throw ApiException('El servidor no confirmó el cambio de rol.');
      }
      if (!mounted) return;
      setState(() {
        _users = [
          for (final u in _users)
            u.id == saved.id ? u.copyWith(role: saved.role) : u
        ];
      });
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Rol actualizado para ${user.fullName}.')));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_message(e))));
      }
    } finally {
      if (mounted) setState(() => _saving = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final operator = StorageService.currentUser;
    if (operator == null || !operator.isAdmin) return const SizedBox.shrink();
    final accent = ThemeService.primaryColor(context);
    final onAccent = ThemeService.onPrimaryColor(context);
    final query = normalizeSearch(_search.text);
    final matches = _users
        .map((user) => user.id == operator.id
            ? user.copyWith(
                officeLocation: operator.officeLocation,
                workModality: operator.workModality,
              )
            : user)
        .where((u) =>
            query.isEmpty ||
            normalizeSearch('${u.fullName} ${u.email} ${u.officeSearch}')
                .contains(query))
        .toList();
    final visible =
        matches.where((u) => _filter == null || u.assignedRole == _filter).toList();
    final filters = <UserRole?>[
      null,
      UserRole.USER,
      UserRole.SUPERVISOR,
      UserRole.ADMIN_EVENTO,
      UserRole.ADMIN,
      if (_filter == UserRole.GESTOR_EVENTO ||
          _users.any((u) => u.role == UserRole.GESTOR_EVENTO))
        UserRole.GESTOR_EVENTO,
    ];
    return SafeArea(
        child: Responsive.constrained(
      context,
      maxTabletWidth: 720,
      child: RefreshIndicator(
          onRefresh: _load,
          color: accent,
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            itemCount: visible.length + 1,
            itemBuilder: (context, index) {
              if (index > 0) return _card(visible[index - 1], operator.id);
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DashboardUserHeader(
                      user: operator,
                      subtitle: operator.role.displayName,
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Nombre, correo o área / oficina',
                        hintStyle: const TextStyle(fontSize: 13),
                        prefixIcon: const Icon(Icons.search_rounded, size: 21),
                        suffixIcon: query.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Limpiar búsqueda',
                                icon: const Icon(Icons.close),
                                onPressed: () => setState(_search.clear)),
                        filled: true,
                        fillColor: ThemeService.cardBg(context),
                        isDense: true,
                        enabledBorder: OutlineInputBorder(
                            borderSide: BorderSide(
                                color: ThemeService.cardBorder(context)),
                            borderRadius: BorderRadius.circular(28)),
                        focusedBorder: OutlineInputBorder(
                            borderSide: BorderSide(color: accent),
                            borderRadius: BorderRadius.circular(28)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final role in filters)
                        ChoiceChip(
                          label: Text(role == null
                              ? 'Todos (${matches.length})'
                              : _roles[role]!),
                          selected: role == _filter,
                          showCheckmark: false,
                          onSelected: (_) => setState(() => _filter = role),
                          shape: const StadiumBorder(),
                          selectedColor: accent,
                          side: BorderSide(
                              color: role == _filter
                                  ? accent
                                  : ThemeService.cardBorder(context)),
                          labelStyle: TextStyle(
                              fontSize: 12,
                              color: role == _filter
                                  ? onAccent
                                  : Theme.of(context).colorScheme.onSurface),
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                        ),
                    ]),
                    const SizedBox(height: 16),
                    if (_loading)
                      LinearProgressIndicator(color: accent)
                    else if (_error != null) ...[
                      Text(_error!),
                      TextButton(
                          onPressed: _load, child: const Text('Reintentar'))
                    ] else if (visible.isEmpty)
                      Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                              _users.isEmpty
                                  ? 'No hay usuarios registrados.'
                                  : 'No hay coincidencias. Prueba con otro filtro.',
                              textAlign: TextAlign.center)),
                  ]);
            },
          )),
    ));
  }

  Widget _card(UserModel user, String operatorId) {
    final theme = Theme.of(context);
    final accent = ThemeService.primaryColor(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final protected = user.id == operatorId ||
        user.role == UserRole.SUPERADMIN ||
        !user.isActive;
    final detail = [
      user.officeSummary,
      if (!user.isActive) 'Inactivo'
    ].whereType<String>().where((v) => v.trim().isNotEmpty).join(' · ');
    return Container(
      key: ValueKey(user.id),
      padding: const EdgeInsets.fromLTRB(14, 15, 14, 8),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
          color: ThemeService.cardBg(context),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: ThemeService.cardBorder(context))),
      child: Column(children: [
        Row(children: [
          AppCachedAvatar(
              imageUrl: user.photoUrl,
              name: user.fullName,
              size: 40,
              backgroundColor: accent.withValues(alpha: 0.15),
              textColor: theme.colorScheme.onSurface),
          const SizedBox(width: 10),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(user.fullName,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w700)),
                Text(detail.isEmpty ? user.email : detail,
                    style: TextStyle(fontSize: 12, color: muted),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
              ])),
          const SizedBox(width: 6),
          ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 112),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 9),
                decoration: BoxDecoration(
                    color: user.isAdmin
                        ? const Color(0xff20bf80).withValues(alpha: 0.22)
                        : accent.withValues(alpha: 0.11),
                    borderRadius: BorderRadius.circular(18)),
                child: Text(_roles[user.assignedRole] ?? 'Sin asignar',
                    style: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.w600)),
              )),
        ]),
        Divider(height: 20, color: ThemeService.cardBorder(context)),
        Row(children: [
          Expanded(
              child: Text(user.id == operatorId ? 'Tu cuenta' : 'Rol asignado',
                  style: const TextStyle(fontSize: 13))),
          if (_saving == user.id)
            const SizedBox.square(
                dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
          else
            Expanded(
                flex: 2,
                child: Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 180),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                              color: ThemeService.cardBorder(context))),
                      child: DropdownButtonHideUnderline(
                          child: DropdownButton<UserRole>(
                        value: user.assignedRole,
                        hint: const Text('Seleccionar'),
                        isDense: true,
                        isExpanded: true,
                        icon: Icon(
                            protected
                                ? Icons.lock_outline_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            size: 18),
                        style: theme.textTheme.bodySmall,
                        items: [
                          for (final role in _roles.keys)
                            if (role != UserRole.SUPERADMIN ||
                                user.role == role)
                              DropdownMenuItem(
                                  value: role,
                                  child: Text(_roles[role]!,
                                      overflow: TextOverflow.ellipsis))
                        ],
                        onChanged: protected || _loading || _saving != null
                            ? null
                            : (role) => _assign(user, role),
                      )),
                    ))),
        ]),
      ]),
    );
  }
}
