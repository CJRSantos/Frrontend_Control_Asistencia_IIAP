import '../../widgets/app_snack_bar.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../utils/responsive.dart';
import 'package:image_picker/image_picker.dart';
import '../../models/user_model.dart';
import '../../services/storage_service.dart';
import '../../services/auth_service.dart';
import '../../services/users_service.dart';
import '../../services/theme_service.dart';
import '../../services/wallpaper_service.dart';
import '../../services/connectivity_service.dart';
import '../../services/notification_service.dart';
import '../../services/event_service.dart';
import '../../services/api_client.dart';
import '../../widgets/photo_viewer_dialog.dart';
import '../../widgets/dashboard_user_header.dart';
import '../../widgets/app_cached_avatar.dart';
import '../wallpaper_screen.dart';
import '../login_screen.dart';
import '../notifications_settings_screen.dart';
import '../notifications_inbox_screen.dart';
import '../../widgets/profile_photo_cropper_dialog.dart';
import '../../widgets/app_toast.dart';

const _officeRoleGroups = <String, List<String>>{
  'Desarrollo': [
    'Back-end',
    'Front-end',
    'Back-end + Front-end',
    'Back-end + Móvil',
    'Front-end + Móvil',
    'Móvil',
  ],
  'Diseño': [
    'Diseño gráfico (Branding)',
    'Diseño UI/UX (Interfaces y Web)',
    'Arte 3D',
    'Diseño XR',
    'Diseño Integral (UI/UX + 3D + XR)',
  ],
  'Híbridos (Desarrollo + Diseño)': [
    'Front-end + Diseño UI/UX',
    'Móvil + Diseño UI/UX',
    'Desarrollo + Arte 3D / XR',
    'Perfil Integral (Desarrollo + Diseño)',
  ],
  'Gestión y Administración': [
    'Administrador General',
    'Jefe de Área',
    'Coordinador',
    'Asistente Administrativo',
    'Soporte TI',
  ],
};

String _normalizeOfficeRole(String? rawPosition, {UserModel? user}) {
  final raw = rawPosition?.trim() ?? '';
  if (raw.isEmpty ||
      raw == 'Personal de la Institución' ||
      raw == 'Sin cargo asignado') {
    return user?.isAdmin == true ? 'Administrador General' : '';
  }

  final lower = raw.toLowerCase();
  for (final options in _officeRoleGroups.values) {
    for (final option in options) {
      if (option.toLowerCase() == lower) {
        return option;
      }
    }
  }

  if (lower.contains('administrador')) return 'Administrador General';
  if (lower.contains('jefe')) return 'Jefe de Área';
  if (lower.contains('coordinador')) return 'Coordinador';
  if (lower.contains('asistente')) return 'Asistente Administrativo';
  if (lower.contains('soporte') || lower.contains('sistemas')) {
    return 'Soporte TI';
  }
  return user?.isAdmin == true ? 'Administrador General' : raw;
}

const _phoneCountries = <({String name, String dialCode, int nationalDigits})>[
  (name: 'Colombia', dialCode: '+57', nationalDigits: 10),
  (name: 'Perú', dialCode: '+51', nationalDigits: 9),
  (name: 'EE. UU. / Canadá', dialCode: '+1', nationalDigits: 10),
  (name: 'España', dialCode: '+34', nationalDigits: 9),
  (name: 'México', dialCode: '+52', nationalDigits: 10),
];

class ProfileTab extends StatefulWidget {
  const ProfileTab({super.key});

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  final ImagePicker _picker = ImagePicker();
  String _selectedOfficeModality = '';
  String _selectedOfficeLocation = '';

  @override
  void initState() {
    super.initState();
    _hydrateOfficeFromLocal();
    _refreshProfile();
  }

  Future<void> _hydrateOfficeFromLocal() async {
    final user = StorageService.currentUser;
    if (user == null) return;
    final prefs = await SharedPreferences.getInstance();
    final location = user.officeLocation?.trim().isNotEmpty == true
        ? user.officeLocation!.trim()
        : (prefs.getString('office_location_${user.id}')?.trim() ?? '');
    final modality = user.workModality?.trim().isNotEmpty == true
        ? user.workModality!.trim()
        : (prefs.getString('office_modality_${user.id}')?.trim() ?? '');
    if (mounted) {
      setState(() {
        _selectedOfficeLocation = location;
        _selectedOfficeModality = modality;
      });
    }
  }

  Future<void> _refreshProfile() async {
    try {
      await AuthService.getProfile();
      final user = StorageService.currentUser;
      if (user != null) {
        final prefs = await SharedPreferences.getInstance();
        final remoteLocation = user.officeLocation?.trim() ?? '';
        final remoteModality = user.workModality?.trim() ?? '';
        final localLocation =
            prefs.getString('office_location_${user.id}')?.trim() ?? '';
        final localModality =
            prefs.getString('office_modality_${user.id}')?.trim() ?? '';

        final effectiveLocation =
            remoteLocation.isNotEmpty ? remoteLocation : localLocation;
        final effectiveModality =
            remoteModality.isNotEmpty ? remoteModality : localModality;

        if (remoteLocation.isNotEmpty) {
          await prefs.setString('office_location_${user.id}', remoteLocation);
        }
        if (remoteModality.isNotEmpty) {
          await prefs.setString('office_modality_${user.id}', remoteModality);
        }
        if (mounted) {
          setState(() {
            _selectedOfficeLocation = effectiveLocation;
            _selectedOfficeModality = effectiveModality;
          });
        }
      }
      if (mounted) {
        setState(() {});
      }
    } catch (_) {}
  }

  Future<void> _syncThemePreferenceToBackend() async {
    final user = StorageService.currentUser;
    if (user == null) return;
    final themeId = ThemeService.currentAccent.id;
    final modeId = ThemeService.currentThemeModeId;
    await StorageService.updateCurrentUser(
      user.copyWith(appTheme: themeId, appThemeMode: modeId),
    );
    try {
      await UsersService.updateProfile({
        'app_theme': themeId,
        'app_theme_mode': modeId,
      });
    } catch (e) {
      debugPrint('Tema guardado localmente; sincronización remota pendiente: $e');
    }
  }

  @override
  void dispose() {
    super.dispose();
  }

  String _detectDocumentType(String? doc) {
    if (doc == null || doc.trim().isEmpty) return 'CC';
    final clean = doc.replaceAll(RegExp(r'''['"\s]'''), '').trim();
    if (RegExp(r'^\d{8}$').hasMatch(clean)) return 'DNI';
    if (RegExp(r'^\d{9,10}$').hasMatch(clean)) return 'CC';
    if (RegExp(r'^[a-zA-Z0-9]{9}$').hasMatch(clean)) return 'CE';
    return 'Pasaporte';
  }

  String _getDocumentLabel(String? doc) {
    if (doc == null || doc.trim().isEmpty) return 'Documento';
    final type = _detectDocumentType(doc);
    if (type == 'CC') return 'CC';
    if (type == 'CE') return 'CE';
    if (type == 'Pasaporte') return 'Pasaporte';
    return 'DNI';
  }

  Future<bool> _updateProfileField({
    required UserModel user,
    String? position,
    String? documentNumber,
    String? phoneNumber,
    String? gender,
    required String fieldName,
  }) async {
    try {
      final updatedUser = user.copyWith(
        position: position ?? user.position,
        documentNumber: documentNumber ?? user.documentNumber,
        phoneNumber: phoneNumber ?? user.phoneNumber,
        gender: gender ?? user.gender,
      );

      // 1. Guardar y refrescar de inmediato en el almacenamiento y sesión local
      await StorageService.updateCurrentUser(updatedUser);

      // 2. Sincronizar en backend y base de datos
      try {
        final profileData = <String, dynamic>{
          if (position != null) 'position': position,
          if (documentNumber != null) 'document_number': documentNumber,
          if (phoneNumber != null) 'phone_number': phoneNumber,
          if (gender != null) 'gender': gender,
        };
        final updatedFromApi = await UsersService.updateProfile(profileData);
        await StorageService.updateCurrentUser(updatedFromApi);
      } catch (err) {
        debugPrint('Error sincronizando perfil con backend: $err');
        final errStr = err.toString();
        if (errStr.contains('ya está registrado') ||
            errStr.contains('documento')) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              AppSnackBar(
                content: const Text(
                    'El número de documento ya está registrado por otro usuario.'),
                backgroundColor: const Color(0xFFEF4444),
                behavior: SnackBarBehavior.floating,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            );
          }
          return false;
        }
      }

      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          AppSnackBar(
            content: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.check_circle_rounded,
                    color: Colors.white, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('$fieldName actualizado exitosamente'),
                ),
              ],
            ),
            backgroundColor: const Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          AppSnackBar(
            content: Text('Error al actualizar $fieldName: $e'),
            backgroundColor: const Color(0xFFEF4444),
            behavior: SnackBarBehavior.floating,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
      return false;
    }
  }

  Future<void> _showEditOfficeDialog(UserModel user) async {
    var selectedRole = _normalizeOfficeRole(user.position, user: user);
    var isSaving = false;
    final primary = ThemeService.primaryColor(context);

    await showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final textColor = isDark ? Colors.white : const Color(0xFF102027);
          final muted =
              isDark ? const Color(0xFF9BAAB5) : const Color(0xFF52636B);
          final surface =
              isDark ? const Color(0xFF172127) : const Color(0xFFF1F4F4);
          final border =
              isDark ? const Color(0xFF33464D) : const Color(0xFFCED8DA);
          final isValid = selectedRole.isNotEmpty;

          Future<void> saveOfficeRole() async {
            if (!isValid || isSaving) return;
            setDialogState(() => isSaving = true);
            final success = await _updateProfileField(
              user: user,
              position: selectedRole,
              fieldName: 'Rol en la oficina',
            );
            if (!ctx.mounted) return;
            if (success) {
              _closeProfileInputDialog(ctx);
            } else {
              setDialogState(() => isSaving = false);
            }
          }

          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: SingleChildScrollView(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 390),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF101A1D) : Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: border),
                  boxShadow: [
                    BoxShadow(
                        color: Colors.black.withValues(alpha: 0.16),
                        blurRadius: 24,
                        offset: const Offset(0, 8))
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                              color: primary.withValues(alpha: 0.13),
                              shape: BoxShape.circle),
                          child: Icon(Icons.work_outline_rounded,
                              color: primary, size: 17)),
                      const SizedBox(width: 9),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text('Rol en la oficina',
                                style: TextStyle(
                                    color: textColor,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700)),
                            Text('Cargo asignado',
                                style: TextStyle(color: muted, fontSize: 10)),
                          ])),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints.tightFor(
                            width: 32, height: 32),
                        padding: EdgeInsets.zero,
                        onPressed: isSaving
                            ? null
                            : () => _closeProfileInputDialog(ctx),
                        icon: Icon(Icons.close_rounded, size: 17, color: muted),
                        style: IconButton.styleFrom(
                            backgroundColor: surface,
                            shape: const CircleBorder()),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    Text('Tu rol',
                        style: TextStyle(
                            color: textColor,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: isSaving
                          ? null
                          : () async {
                              final role = await showModalBottomSheet<String>(
                                context: ctx,
                                isScrollControlled: true,
                                builder: (sheetContext) => SafeArea(
                                  child: DraggableScrollableSheet(
                                    expand: false,
                                    initialChildSize: 0.72,
                                    minChildSize: 0.45,
                                    maxChildSize: 0.92,
                                    builder: (context, scrollController) =>
                                        ListView(
                                      controller: scrollController,
                                      padding: const EdgeInsets.all(16),
                                      children: [
                                        Text('Selecciona tu rol',
                                            style: TextStyle(
                                                color: textColor,
                                                fontSize: 17,
                                                fontWeight: FontWeight.w700)),
                                        for (final group
                                            in _officeRoleGroups.entries) ...[
                                          Padding(
                                            padding: const EdgeInsets.only(
                                                top: 18, bottom: 6),
                                            child: Text(group.key,
                                                style: TextStyle(
                                                    color: primary,
                                                    fontSize: 13,
                                                    fontWeight:
                                                        FontWeight.w700)),
                                          ),
                                          for (final option in group.value)
                                            ListTile(
                                              title: Text(option,
                                                  softWrap: true,
                                                  style: TextStyle(
                                                      color: textColor,
                                                      fontSize: 14)),
                                              trailing: Icon(
                                                selectedRole == option
                                                    ? Icons.radio_button_checked
                                                    : Icons.radio_button_off,
                                                color: selectedRole == option
                                                    ? primary
                                                    : muted,
                                              ),
                                              onTap: () => Navigator.pop(
                                                  context, option),
                                            ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              );
                              if (role != null && ctx.mounted) {
                                setDialogState(() => selectedRole = role);
                              }
                            },
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 11),
                        decoration: BoxDecoration(
                          color: surface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: border),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                selectedRole.isEmpty
                                    ? 'Selecciona un rol'
                                    : selectedRole,
                                softWrap: true,
                                style: TextStyle(
                                    color: selectedRole.isEmpty
                                        ? muted
                                        : textColor,
                                    fontSize: 12),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(Icons.keyboard_arrow_down_rounded,
                                color: muted, size: 20),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(
                          child: TextButton(
                              onPressed: isSaving
                                  ? null
                                  : () => _closeProfileInputDialog(ctx),
                              style: TextButton.styleFrom(
                                  backgroundColor:
                                      ThemeService.secondaryButtonBg(ctx),
                                  foregroundColor:
                                      ThemeService.secondaryButtonFg(ctx),
                                  minimumSize: const Size.fromHeight(36),
                                  padding: EdgeInsets.zero),
                              child: const Text('Cancelar',
                                  style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600)))),
                      const SizedBox(width: 8),
                      Expanded(
                          child: ElevatedButton(
                              onPressed:
                                  isSaving || !isValid ? null : saveOfficeRole,
                              style: ElevatedButton.styleFrom(
                                  backgroundColor: primary,
                                  foregroundColor: ThemeService.onColor(primary),
                                  disabledBackgroundColor:
                                      primary.withValues(alpha: 0.36),
                                  disabledForegroundColor:
                                      ThemeService.onColor(primary)
                                          .withValues(alpha: 0.72),
                                  minimumSize: const Size.fromHeight(36),
                                  padding: EdgeInsets.zero),
                              child: isSaving
                                  ? SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: ThemeService.onColor(primary)))
                                  : const Text('Guardar',
                                      style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700)))),
                    ]),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showEditOfficeLocationDialog(UserModel user) async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final modalityKey = 'office_modality_${user.id}';
    final locationKey = 'office_location_${user.id}';
    final initialModality = (user.workModality?.trim().isNotEmpty == true
            ? user.workModality!.trim()
            : (prefs.getString(modalityKey)?.trim() ?? _selectedOfficeModality))
        .trim();
    const modalities = ['Híbrido', 'Presencial', 'Remoto'];
    String selectedModality =
        modalities.contains(initialModality) ? initialModality : 'Presencial';
    final initialLocation = (user.officeLocation?.trim().isNotEmpty == true
            ? user.officeLocation!.trim()
            : (prefs.getString(locationKey)?.trim() ?? _selectedOfficeLocation))
        .trim();

    String? selectedOffice;
    List<OfficeOption> offices = [];
    bool isLoadingOffices = true;
    String? officesError;
    String? saveError;
    bool isSaving = false;
    bool hasStartedLoad = false;

    await showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final primary = ThemeService.primaryColor(ctx);
          final onPrimary = ThemeService.onColor(primary);
          final dialogBg = ThemeService.cardBg(ctx);
          final text = ThemeService.surfaceTextColor(ctx);
          final muted = ThemeService.subtextColor(ctx);
          final fill = ThemeService.secondaryButtonBg(ctx);
          final border = ThemeService.cardBorder(ctx);

          Future<void> loadOffices() async {
            setDialogState(() {
              isLoadingOffices = true;
              officesError = null;
            });
            try {
              final fetched = await UsersService.getOffices();
              if (!ctx.mounted) return;
              final names = fetched.map((o) => o.name).toList();
              String? nextSelection = selectedOffice;
              if (nextSelection == null &&
                  initialLocation.isNotEmpty &&
                  names.contains(initialLocation)) {
                nextSelection = initialLocation;
              } else if (nextSelection != null &&
                  !names.contains(nextSelection)) {
                nextSelection = null;
              }
              setDialogState(() {
                offices = fetched;
                selectedOffice = nextSelection;
                isLoadingOffices = false;
              });
            } catch (e) {
              if (!ctx.mounted) return;
              setDialogState(() {
                offices = [];
                isLoadingOffices = false;
                officesError =
                    'No se pudieron cargar las oficinas desde el servidor.';
              });
            }
          }

          if (!hasStartedLoad) {
            hasStartedLoad = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (ctx.mounted) loadOffices();
            });
          }

          final canSave = !isSaving &&
              !isLoadingOffices &&
              offices.isNotEmpty &&
              selectedOffice != null &&
              selectedOffice!.trim().isNotEmpty;

          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 400),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              decoration: BoxDecoration(
                color: dialogBg,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: border),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: primary.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.apartment_rounded,
                        color: primary,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Seleccionar oficina',
                            style: TextStyle(
                              color: text,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Sede y modalidad de trabajo',
                            style: TextStyle(color: muted, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(
                        width: 32,
                        height: 32,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: isSaving
                          ? null
                          : () => _closeProfileInputDialog(ctx),
                      icon: Icon(Icons.close_rounded, size: 17, color: text),
                      style: IconButton.styleFrom(
                        backgroundColor: fill,
                        shape: const CircleBorder(),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 14),
                  Text(
                    'Sede principal',
                    style: TextStyle(
                      color: text,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (isLoadingOffices)
                    Container(
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: fill,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: border),
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: primary,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Cargando oficinas disponibles...',
                              style: TextStyle(color: muted, fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (officesError != null)
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444)
                            .withValues(alpha: isDark ? 0.16 : 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: const Color(0xFFEF4444).withValues(alpha: 0.4),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.error_outline_rounded,
                            size: 18,
                            color: Color(0xFFEF4444),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              officesError!,
                              style: TextStyle(color: text, fontSize: 11.5),
                            ),
                          ),
                          TextButton(
                            onPressed: isSaving ? null : loadOffices,
                            style: TextButton.styleFrom(
                              foregroundColor: primary,
                              visualDensity: VisualDensity.compact,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            child: const Text(
                              'Reintentar',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (offices.isEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        color: fill,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: border),
                      ),
                      child: Text(
                        'No hay oficinas institucionales registradas.',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    )
                  else
                    DropdownButtonFormField<String>(
                      initialValue: selectedOffice,
                      isExpanded: true,
                      dropdownColor: dialogBg,
                      hint: Text(
                        'Selecciona una oficina',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                      icon: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: muted,
                        size: 20,
                      ),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: fill,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: border),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: primary, width: 1.4),
                        ),
                      ),
                      style: TextStyle(color: text, fontSize: 12),
                      items: offices
                          .map(
                            (office) => DropdownMenuItem<String>(
                              value: office.name,
                              child: Text(
                                office.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: text, fontSize: 12),
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: isSaving
                          ? null
                          : (value) {
                              if (value != null) {
                                setDialogState(() {
                                  selectedOffice = value;
                                  saveError = null;
                                });
                              }
                            },
                    ),
                  const SizedBox(height: 12),
                  Text(
                    'Modalidad',
                    style: TextStyle(
                      color: text,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: modalities.map((option) {
                      final selected = selectedModality == option;
                      return Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(
                            right: option == modalities.last ? 0 : 6,
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: isSaving
                                ? null
                                : () => setDialogState(
                                      () => selectedModality = option,
                                    ),
                            child: Container(
                              height: 32,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: selected ? primary : fill,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: selected ? primary : border,
                                ),
                              ),
                              child: Text(
                                option,
                                style: TextStyle(
                                  color: selected ? onPrimary : text,
                                  fontSize: 11.5,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  if (saveError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      saveError!,
                      style: const TextStyle(
                        color: Color(0xFFEF4444),
                        fontSize: 11,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(
                      child: TextButton(
                        onPressed: isSaving
                            ? null
                            : () => _closeProfileInputDialog(ctx),
                        style: TextButton.styleFrom(
                          backgroundColor: fill,
                          foregroundColor: text,
                          minimumSize: const Size.fromHeight(38),
                          shape: const StadiumBorder(),
                          padding: EdgeInsets.zero,
                        ),
                        child: const Text(
                          'Cancelar',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: !canSave
                            ? null
                            : () async {
                                final chosenOffice = selectedOffice!.trim();
                                setDialogState(() {
                                  isSaving = true;
                                  saveError = null;
                                });
                                try {
                                  final updatedUser =
                                      await UsersService.updateProfile({
                                    'office_location': chosenOffice,
                                    'work_modality': selectedModality,
                                  });
                                  await StorageService.updateCurrentUser(
                                    updatedUser.copyWith(
                                      officeLocation: chosenOffice,
                                      workModality: selectedModality,
                                    ),
                                  );
                                  await prefs.setString(
                                    locationKey,
                                    chosenOffice,
                                  );
                                  await prefs.setString(
                                    modalityKey,
                                    selectedModality,
                                  );
                                  if (mounted) {
                                    setState(() {
                                      _selectedOfficeLocation = chosenOffice;
                                      _selectedOfficeModality =
                                          selectedModality;
                                    });
                                  }
                                  if (ctx.mounted) {
                                    _closeProfileInputDialog(ctx);
                                  }
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      AppSnackBar(
                                        content: const Text(
                                          'Oficina y modalidad guardadas correctamente.',
                                        ),
                                        backgroundColor:
                                            const Color(0xFF10B981),
                                        behavior: SnackBarBehavior.floating,
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                        ),
                                      ),
                                    );
                                  }
                                } catch (e) {
                                  if (!ctx.mounted) return;
                                  setDialogState(() {
                                    isSaving = false;
                                    saveError =
                                        'No se pudo guardar en el servidor. Intenta nuevamente.';
                                  });
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primary,
                          foregroundColor: onPrimary,
                          disabledBackgroundColor:
                              primary.withValues(alpha: 0.36),
                          disabledForegroundColor:
                              onPrimary.withValues(alpha: 0.72),
                          minimumSize: const Size.fromHeight(38),
                          shape: const StadiumBorder(),
                          elevation: 0,
                          padding: EdgeInsets.zero,
                        ),
                        child: isSaving
                            ? SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: onPrimary,
                                ),
                              )
                            : const Text(
                                'Guardar',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                    ),
                  ]),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showEditDocumentDialog(UserModel user) async {
    var selectedDocType = _detectDocumentType(user.documentNumber);
    final originalDocument = user.documentNumber ?? '';
    final controller = TextEditingController(
      text: selectedDocType == 'CC'
          ? _formatDocumentThousands(
              originalDocument.replaceAll(RegExp(r'\D'), ''))
          : originalDocument,
    );
    var isSaving = false;
    final primary = ThemeService.primaryColor(context);

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final surface =
              isDark ? const Color(0xFF172127) : const Color(0xFFF1F4F4);
          final textColor = isDark ? Colors.white : const Color(0xFF102027);
          final muted =
              isDark ? const Color(0xFF9BAAB5) : const Color(0xFF52636B);
          final border =
              isDark ? const Color(0xFF33464D) : const Color(0xFFCED8DA);
          final maxDigits = selectedDocType == 'CC'
              ? 10
              : (selectedDocType == 'DNI' ? 8 : 12);
          final rawDocument = controller.text
              .replaceAll(RegExp(r'[^a-zA-Z0-9]'), '')
              .toUpperCase();
          final isValid = switch (selectedDocType) {
            'CC' => RegExp(r'^\d{6,10}$').hasMatch(rawDocument),
            'DNI' => RegExp(r'^\d{8}$').hasMatch(rawDocument),
            'CE' => RegExp(r'^[A-Z0-9]{9}$').hasMatch(rawDocument),
            _ => rawDocument.length >= 6 && rawDocument.length <= 12,
          };

          Future<void> saveDocument() async {
            if (!isValid || isSaving) return;
            setDialogState(() => isSaving = true);
            final success = await _updateProfileField(
              user: user,
              documentNumber: rawDocument,
              fieldName: 'Documento',
            );
            if (!ctx.mounted) return;
            if (success) {
              _closeProfileInputDialog(ctx);
            } else {
              setDialogState(() => isSaving = false);
            }
          }

          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 390),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF101A1D) : Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: border),
                boxShadow: [
                  BoxShadow(
                      color: Colors.black.withValues(alpha: 0.16),
                      blurRadius: 24,
                      offset: const Offset(0, 8))
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                            color: primary.withValues(alpha: 0.13),
                            shape: BoxShape.circle),
                        child: Icon(Icons.badge_outlined,
                            color: primary, size: 18)),
                    const SizedBox(width: 9),
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text(
                              user.documentNumber?.isNotEmpty == true
                                  ? 'Editar documento'
                                  : 'Agregar documento',
                              style: TextStyle(
                                  color: textColor,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700)),
                          Text('Identificación personal',
                              style: TextStyle(color: muted, fontSize: 10)),
                        ])),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      constraints:
                          const BoxConstraints.tightFor(width: 32, height: 32),
                      padding: EdgeInsets.zero,
                      onPressed:
                          isSaving ? null : () => _closeProfileInputDialog(ctx),
                      icon: Icon(Icons.close_rounded, size: 17, color: muted),
                      style: IconButton.styleFrom(
                          backgroundColor: surface,
                          shape: const CircleBorder()),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  Text('Tipo de documento',
                      style: TextStyle(
                          color: textColor,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  DropdownButtonFormField<String>(
                    initialValue: selectedDocType,
                    isExpanded: true,
                    icon: Icon(Icons.keyboard_arrow_down_rounded,
                        color: muted, size: 18),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: surface,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 11, vertical: 0),
                      constraints:
                          const BoxConstraints(minHeight: 36, maxHeight: 40),
                      enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(13),
                          borderSide: BorderSide(color: border)),
                      focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(13),
                          borderSide: BorderSide(color: primary, width: 1.2)),
                    ),
                    style: TextStyle(color: textColor, fontSize: 10.5),
                    items: const [
                      DropdownMenuItem(
                          value: 'CC',
                          child: Text('Cédula de ciudadanía (CC)')),
                      DropdownMenuItem(
                          value: 'DNI', child: Text('DNI (8 dígitos)')),
                      DropdownMenuItem(
                          value: 'CE',
                          child: Text('Carné de extranjería (CE)')),
                      DropdownMenuItem(
                          value: 'Pasaporte', child: Text('Pasaporte')),
                    ],
                    onChanged: isSaving
                        ? null
                        : (value) {
                            if (value == null) return;
                            setDialogState(() {
                              selectedDocType = value;
                              final clean = controller.text
                                  .replaceAll(RegExp(r'[^a-zA-Z0-9]'), '')
                                  .toUpperCase();
                              controller.value = TextEditingValue(
                                  text: value == 'CC'
                                      ? _formatDocumentThousands(clean)
                                      : clean,
                                  selection: TextSelection.collapsed(
                                      offset: value == 'CC'
                                          ? _formatDocumentThousands(clean)
                                              .length
                                          : clean.length));
                            });
                          },
                  ),
                  const SizedBox(height: 9),
                  Text('Número de documento',
                      style: TextStyle(
                          color: textColor,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  TextField(
                    controller: controller,
                    autofocus: false,
                    keyboardType: selectedDocType == 'CE' ||
                            selectedDocType == 'Pasaporte'
                        ? TextInputType.text
                        : TextInputType.number,
                    onChanged: (_) => setDialogState(() {}),
                    inputFormatters: selectedDocType == 'CC'
                        ? [_GroupedDigitsFormatter(maxDigits: maxDigits)]
                        : [
                            FilteringTextInputFormatter.allow(RegExp(
                                selectedDocType == 'DNI'
                                    ? r'\d'
                                    : r'[a-zA-Z0-9]')),
                            LengthLimitingTextInputFormatter(maxDigits)
                          ],
                    decoration: InputDecoration(
                      hintText: selectedDocType == 'CC'
                          ? '1.045.892.310'
                          : 'Ingresa el número',
                      hintStyle: TextStyle(color: muted, fontSize: 10.5),
                      filled: true,
                      fillColor: surface,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 11, vertical: 8),
                      isDense: true,
                      enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(13),
                          borderSide: BorderSide(color: border)),
                      focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(13),
                          borderSide: BorderSide(color: primary, width: 1.2)),
                    ),
                    style: TextStyle(
                        color: textColor, fontSize: 11, letterSpacing: 0.4),
                  ),
                  const SizedBox(height: 3),
                  Text('Ingresa tu número sin espacios ni guiones.',
                      style: TextStyle(color: muted, fontSize: 9.5)),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                        child: TextButton(
                            onPressed: isSaving
                                ? null
                                : () => _closeProfileInputDialog(ctx),
                            style: TextButton.styleFrom(
                                backgroundColor:
                                    ThemeService.secondaryButtonBg(ctx),
                                foregroundColor:
                                    ThemeService.secondaryButtonFg(ctx),
                                minimumSize: const Size.fromHeight(36),
                                padding: EdgeInsets.zero),
                            child: const Text('Cancelar',
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600)))),
                    const SizedBox(width: 8),
                    Expanded(
                        child: ElevatedButton(
                            onPressed:
                                isSaving || !isValid ? null : saveDocument,
                            style: ElevatedButton.styleFrom(
                                backgroundColor: primary,
                                foregroundColor: ThemeService.onColor(primary),
                                disabledBackgroundColor:
                                    primary.withValues(alpha: 0.36),
                                disabledForegroundColor:
                                    ThemeService.onColor(primary)
                                        .withValues(alpha: 0.72),
                                minimumSize: const Size.fromHeight(36),
                                padding: EdgeInsets.zero),
                            child: isSaving
                                ? SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: ThemeService.onColor(primary)))
                                : const Text('Guardar',
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700)))),
                  ]),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  String _formatDocumentThousands(String digits) {
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }

  void _closeProfileInputDialog(BuildContext dialogContext) {
    FocusManager.instance.primaryFocus?.unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (dialogContext.mounted) {
        Navigator.of(dialogContext).pop();
      }
    });
  }

  Future<void> _showEditPhoneDialog(UserModel user) async {
    final storedPhone = user.phoneNumber ?? '';
    final compactStoredPhone = storedPhone.replaceAll(RegExp(r'\s+'), '');
    var selectedPrefix = '+51';
    var initialDigits = storedPhone.replaceAll(RegExp(r'\D'), '');
    for (final country in _phoneCountries) {
      if (!compactStoredPhone.startsWith(country.dialCode)) continue;
      selectedPrefix = country.dialCode;
      initialDigits = compactStoredPhone
          .substring(country.dialCode.length)
          .replaceAll(RegExp(r'\D'), '');
      break;
    }
    final controller =
        TextEditingController(text: _formatPhoneNumber(initialDigits));
    var isSaving = false;
    final primary = ThemeService.primaryColor(context);

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final textColor = isDark ? Colors.white : const Color(0xFF102027);
          final muted =
              isDark ? const Color(0xFF9BAAB5) : const Color(0xFF52636B);
          final surface =
              isDark ? const Color(0xFF172127) : const Color(0xFFF1F4F4);
          final border =
              isDark ? const Color(0xFF33464D) : const Color(0xFFCED8DA);
          final digits = controller.text.replaceAll(RegExp(r'\D'), '');
          final selectedCountry = _phoneCountries.firstWhere(
            (country) => country.dialCode == selectedPrefix,
          );
          final requiredDigits = selectedCountry.nationalDigits;
          final isValid = digits.length == requiredDigits;

          Future<void> savePhone() async {
            if (!isValid || isSaving) return;
            setDialogState(() => isSaving = true);
            final success = await _updateProfileField(
              user: user,
              phoneNumber: '$selectedPrefix$digits',
              fieldName: 'Teléfono',
            );
            if (!ctx.mounted) return;
            if (success) {
              _closeProfileInputDialog(ctx);
            } else {
              setDialogState(() => isSaving = false);
            }
          }

          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: SingleChildScrollView(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 390),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF101A1D) : Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: border),
                  boxShadow: [
                    BoxShadow(
                        color: Colors.black.withValues(alpha: 0.16),
                        blurRadius: 24,
                        offset: const Offset(0, 8))
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                              color: primary.withValues(alpha: 0.13),
                              shape: BoxShape.circle),
                          child: Icon(Icons.call_outlined,
                              color: primary, size: 17)),
                      const SizedBox(width: 9),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(
                                user.phoneNumber?.isNotEmpty == true
                                    ? 'Editar teléfono'
                                    : 'Agregar teléfono',
                                style: TextStyle(
                                    color: textColor,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700)),
                            Text('Número de contacto móvil',
                                style: TextStyle(color: muted, fontSize: 10)),
                          ])),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints.tightFor(
                            width: 32, height: 32),
                        padding: EdgeInsets.zero,
                        onPressed: isSaving
                            ? null
                            : () => _closeProfileInputDialog(ctx),
                        icon: Icon(Icons.close_rounded, size: 17, color: muted),
                        style: IconButton.styleFrom(
                            backgroundColor: surface,
                            shape: const CircleBorder()),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Expanded(
                        flex: 5,
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('País',
                                  style: TextStyle(
                                      color: textColor,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600)),
                              const SizedBox(height: 4),
                              DropdownButtonFormField<String>(
                                initialValue: selectedPrefix,
                                isExpanded: true,
                                icon: Icon(Icons.keyboard_arrow_down_rounded,
                                    color: muted, size: 16),
                                decoration: InputDecoration(
                                  filled: true,
                                  fillColor: surface,
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 0),
                                  constraints: const BoxConstraints(
                                      minHeight: 36, maxHeight: 38),
                                  enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      borderSide: BorderSide(color: border)),
                                  focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      borderSide: BorderSide(
                                          color: primary, width: 1.2)),
                                ),
                                style:
                                    TextStyle(color: textColor, fontSize: 9.5),
                                selectedItemBuilder: (context) =>
                                    _phoneCountries
                                        .map((country) => Align(
                                              alignment: Alignment.centerLeft,
                                              child: Text(
                                                  '${country.name} (${country.dialCode})',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                      color: textColor,
                                                      fontSize: 8.5)),
                                            ))
                                        .toList(),
                                items: _phoneCountries
                                    .map((country) => DropdownMenuItem(
                                        value: country.dialCode,
                                        child: Text(
                                            '${country.name} (${country.dialCode})',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis)))
                                    .toList(),
                                onChanged: isSaving
                                    ? null
                                    : (value) {
                                        if (value == null) return;
                                        final country =
                                            _phoneCountries.firstWhere(
                                          (item) => item.dialCode == value,
                                        );
                                        final currentDigits = controller.text
                                            .replaceAll(RegExp(r'\D'), ''); 
                                        final adjustedDigits =
                                            currentDigits.substring(
                                                0,
                                                currentDigits.length <
                                                        country.nationalDigits
                                                    ? currentDigits.length
                                                    : country.nationalDigits);
                                        setDialogState(() {
                                          selectedPrefix = value;
                                          controller.value = TextEditingValue(
                                            text: _formatPhoneNumber(
                                                adjustedDigits),
                                            selection: TextSelection.collapsed(
                                                offset: _formatPhoneNumber(
                                                        adjustedDigits)
                                                    .length),
                                          );
                                        });
                                      },
                              ),
                            ]),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                          flex: 7,
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Número de teléfono',
                                    style: TextStyle(
                                        color: textColor,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600)),
                                const SizedBox(height: 4),
                                TextField(
                                  controller: controller,
                                  autofocus: false,
                                  keyboardType: TextInputType.phone,
                                  onChanged: (_) => setDialogState(() {}),
                                  inputFormatters: [
                                    _PhoneNumberFormatter(
                                        maxDigits: requiredDigits)
                                  ],
                                  decoration: InputDecoration(
                                    hintText: 'Ingresa $requiredDigits dígitos',
                                    hintStyle:
                                        TextStyle(color: muted, fontSize: 10.5),
                                    filled: true,
                                    fillColor: surface,
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 10),
                                    enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        borderSide: BorderSide(color: border)),
                                    focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        borderSide: BorderSide(
                                            color: primary, width: 1.2)),
                                  ),
                                  style:
                                      TextStyle(color: textColor, fontSize: 11),
                                ),
                              ])),
                    ]),
                    if (digits.isNotEmpty && !isValid) ...[
                      const SizedBox(height: 5),
                      Text(
                        'Para ${selectedCountry.name}, ingresa exactamente $requiredDigits dígitos.',
                        style: const TextStyle(
                            color: Color(0xFFDC2626), fontSize: 9.5),
                      ),
                    ],
                    const SizedBox(height: 5),
                    Text(
                        'Usaremos este número para avisos de turno y recuperación de acceso.',
                        style: TextStyle(
                            color: muted, fontSize: 9.5, height: 1.2)),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(
                          child: TextButton(
                              onPressed: isSaving
                                  ? null
                                  : () => _closeProfileInputDialog(ctx),
                              style: TextButton.styleFrom(
                                  backgroundColor:
                                      ThemeService.secondaryButtonBg(ctx),
                                  foregroundColor:
                                      ThemeService.secondaryButtonFg(ctx),
                                  minimumSize: const Size.fromHeight(36),
                                  padding: EdgeInsets.zero),
                              child: const Text('Cancelar',
                                  style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600)))),
                      const SizedBox(width: 8),
                      Expanded(
                          child: ElevatedButton(
                              onPressed:
                                  isSaving || !isValid ? null : savePhone,
                              style: ElevatedButton.styleFrom(
                                  backgroundColor: primary,
                                  foregroundColor: ThemeService.onColor(primary),
                                  disabledBackgroundColor:
                                      primary.withValues(alpha: 0.36),
                                  disabledForegroundColor:
                                      ThemeService.onColor(primary)
                                          .withValues(alpha: 0.72),
                                  minimumSize: const Size.fromHeight(36),
                                  padding: EdgeInsets.zero),
                              child: isSaving
                                  ? SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: ThemeService.onColor(primary)))
                                  : const Text('Guardar',
                                      style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700)))),
                    ]),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  String _formatPhoneNumber(String digits) {
    final clean = digits.replaceAll(RegExp(r'\D'), '');
    if (clean.length <= 3) return clean;
    if (clean.length <= 6) {
      return '${clean.substring(0, 3)} ${clean.substring(3)}';
    }
    return '${clean.substring(0, 3)} ${clean.substring(3, 6)} ${clean.substring(6)}';
  }

  String _formatStoredPhoneForDisplay(String phone) {
    final normalized = phone.replaceAll(RegExp(r'\s+'), '');
    for (final country in _phoneCountries) {
      if (!normalized.startsWith(country.dialCode)) continue;
      final digits = normalized
          .substring(country.dialCode.length)
          .replaceAll(RegExp(r'\D'), '');
      return '${country.dialCode} ${_formatPhoneNumber(digits)}';
    }
    return phone;
  }

  Future<void> _showEditGenderDialog(UserModel user) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final background = isDark ? const Color(0xFF0F172A) : Colors.white;
    final border = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final text = isDark ? Colors.white : const Color(0xFF0F172A);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
          decoration: BoxDecoration(
            color: background,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            border: Border.all(color: border),
          ),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Selecciona tu género',
                    style: TextStyle(
                        color: text,
                        fontSize: 17,
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                for (final choice in const [
                  ('FEMENINO', 'Femenino'),
                  ('MASCULINO', 'Masculino')
                ])
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(choice.$2, style: TextStyle(color: text)),
                    trailing: user.gender == choice.$1
                        ? Icon(Icons.check_circle,
                            color: ThemeService.primaryColor(ctx))
                        : null,
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      await _updateProfileField(
                          user: user, gender: choice.$1, fieldName: 'género');
                    },
                  ),
              ]),
        ),
      ),
    );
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
      _showPhotoOptions();
    }
  }

  Future<void> _pickAndUploadPhoto(ImageSource source) async {
    try {
      final XFile? file = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 92,
      );

      if (file == null) return;

      final rawBytes = await file.readAsBytes();
      if (!mounted) return;

      // Abrir el recortador de foto interactivo y responsivo
      final croppedBytes = await ProfilePhotoCropperDialog.show(
        context: context,
        imageBytes: rawBytes,
      );

      // Si el usuario canceló el recorte, no subir
      if (croppedBytes == null || !mounted) return;

      final base64Image = 'data:image/png;base64,${base64Encode(croppedBytes)}';

      // 1. CAMBIO INSTANTÁNEO (0 ms, estilo WhatsApp):
      // Aplicar el cambio al avatar de inmediato para que se refleje sin demoras
      final currentUser = StorageService.currentUser;
      if (currentUser != null) {
        await StorageService.updateCurrentUser(
            currentUser.copyWith(photoUrl: base64Image));
      }

      if (!mounted) return;
      AppToast.show(
        context,
        title: 'Foto de perfil actualizada',
        subtitle: 'Tu nueva foto ya está visible.',
        icon: Icons.check_circle_rounded,
        accentColor: const Color(0xFF10B981),
      );

      // 2. Sincronización transparente en segundo plano con el servidor:
      try {
        final newRemoteUrl = await UsersService.uploadPhotoBase64(base64Image,
            updateStorage: false);
        if (newRemoteUrl.isNotEmpty) {
          if (mounted) {
            try {
              final provider = appCachedImageProvider(newRemoteUrl);
              if (provider != null) {
                await precacheImage(provider, context);
              }
            } catch (_) {}
          }
          final userNow = StorageService.currentUser;
          if (userNow != null) {
            await StorageService.updateCurrentUser(
                userNow.copyWith(photoUrl: newRemoteUrl));
          }
        }
      } on TimeoutException {
        debugPrint('Upload timed out, keeping local photo');
      } on ApiException catch (e) {
        debugPrint('Sync ApiException: ${e.message}');
      } catch (err) {
        debugPrint('Sync error: $err');
      }
    } catch (e) {
      if (!mounted) return;
      AppToast.show(
        context,
        title: 'Error al cambiar foto',
        subtitle: '$e',
        icon: Icons.error_outline_rounded,
        accentColor: const Color(0xFFEF4444),
      );
    }
  }

  void _showPhotoOptions() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.85,
            ),
            child: Container(
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF13111C) : Colors.white,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border.all(
                  color: ThemeService.cardBorder(ctx),
                  width: 1,
                ),
              ),
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'FOTO DE PERFIL',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 15,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.bold,
                        color: ThemeService.primaryColor(ctx),
                      ),
                    ),
                    const SizedBox(height: 20),
                    ListTile(
                      leading: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: ThemeService.containerColor(ctx),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.camera_alt_rounded,
                          color: ThemeService.primaryColor(ctx),
                          size: 22,
                        ),
                      ),
                      title: Text(
                        'Tomar Foto con la Cámara',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color:
                              isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                      subtitle: Text(
                        'Usa la cámara de tu teléfono móvil',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B),
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        _pickAndUploadPhoto(ImageSource.camera);
                      },
                    ),
                    const SizedBox(height: 8),
                    ListTile(
                      leading: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: ThemeService.containerColor(ctx),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.photo_library_rounded,
                          color: ThemeService.primaryColor(ctx),
                          size: 22,
                        ),
                      ),
                      title: Text(
                        'Elegir de la Galería',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color:
                              isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                      subtitle: Text(
                        'Selecciona una imagen de tu galería',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B),
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        _pickAndUploadPhoto(ImageSource.gallery);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // --- DIÁLOGO PARA CAMBIAR CONTRASEÑA CON CÓDIGO AL CORREO (MISMO FLUJO QUE OLVIDASTE CONTRASEÑA) ---
  Future<void> _showChangePasswordDialog(UserModel user,
      [BuildContext? sourceContext]) async {
    final dialogContext = sourceContext ?? context;
    final codeController = TextEditingController();
    final newPwController = TextEditingController();
    final confirmPwController = TextEditingController();

    int step =
        1; // 1: Solicitar código al correo, 2: Ingresar código y nueva contraseña
    bool obscureNew = true;
    bool obscureConfirm = true;
    bool isSubmitting = false;
    String? errorMessage;

    await showDialog(
      context: dialogContext,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final primaryColor = ThemeService.primaryColor(context);

          return AlertDialog(
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            titlePadding: const EdgeInsets.fromLTRB(16, 14, 10, 4),
            contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            actionsPadding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
            actionsAlignment: MainAxisAlignment.spaceBetween,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            backgroundColor: ThemeService.cardBg(context),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: (step == 1 ? primaryColor : Colors.green)
                        .withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    step == 1
                        ? Icons.mark_email_read_outlined
                        : Icons.lock_reset_rounded,
                    color: step == 1 ? primaryColor : Colors.green,
                    size: 19,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    step == 1
                        ? 'Cambiar contrase\u00f1a'
                        : 'Verificar y cambiar',
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  constraints:
                      const BoxConstraints.tightFor(width: 34, height: 34),
                  padding: EdgeInsets.zero,
                  onPressed:
                      isSubmitting ? null : () => Navigator.of(ctx).pop(),
                  icon: Icon(Icons.close_rounded,
                      size: 18,
                      color: isDark
                          ? const Color(0xFFB3C0C8)
                          : const Color(0xFF52636B)),
                  style: IconButton.styleFrom(
                      backgroundColor: isDark
                          ? const Color(0xFF253238)
                          : const Color(0xFFF1F3F3),
                      shape: const CircleBorder()),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (step == 1) ...[
                    Text('Verificaci\u00f3n por correo',
                        style: TextStyle(
                            fontSize: 11,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B))),
                    const SizedBox(height: 10),

                    // Tarjeta de Correo Destino (Solo lectura)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF172127)
                            : const Color(0xFFF1F4F4),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: primaryColor, width: .9),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.mail_outline_rounded,
                              size: 18, color: primaryColor),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              user.email,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Icon(Icons.check_circle_outline_rounded,
                              size: 17, color: primaryColor),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Center(
                      child: TextButton(
                        style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 5),
                            minimumSize: const Size(0, 30),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                        onPressed: isSubmitting
                            ? null
                            : () {
                                setModalState(() {
                                  step = 2;
                                  errorMessage = null;
                                });
                              },
                        child: const Text(
                            '\u00bfYa tienes un c\u00f3digo?  Ingresa aqu\u00ed',
                            style: TextStyle(fontSize: 11.5)),
                      ),
                    ),
                  ] else ...[
                    Text(
                      'Ingresa el código de seguridad enviado a:\n${user.email}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Código de Seguridad
                    const Text('Código de Verificación *',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: codeController,
                      keyboardType: TextInputType.text,
                      decoration: InputDecoration(
                        hintText: 'Ingresa el código recibido en tu correo',
                        prefixIcon: const Icon(Icons.pin_outlined, size: 20),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10)),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        icon: const Icon(Icons.replay_rounded, size: 15),
                        label: const Text('Reenviar código al correo',
                            style: TextStyle(fontSize: 11.5)),
                        onPressed: isSubmitting
                            ? null
                            : () async {
                                setModalState(() => isSubmitting = true);
                                try {
                                  final msg = await AuthService.forgotPassword(
                                      user.email);
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      AppSnackBar(
                                          content: Text(msg),
                                          backgroundColor: Colors.green),
                                    );
                                  }
                                } catch (e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      AppSnackBar(
                                          content: Text('Error: $e'),
                                          backgroundColor: Colors.red),
                                    );
                                  }
                                } finally {
                                  setModalState(() => isSubmitting = false);
                                }
                              },
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Nueva Contraseña
                    const Text('Nueva Contraseña Fuerte *',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: newPwController,
                      obscureText: obscureNew,
                      decoration: InputDecoration(
                        hintText:
                            'Mínimo 8 caract. con símbolos o guiones (- _)',
                        prefixIcon:
                            const Icon(Icons.security_rounded, size: 20),
                        suffixIcon: IconButton(
                          icon: Icon(
                              obscureNew
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 20),
                          onPressed: () =>
                              setModalState(() => obscureNew = !obscureNew),
                        ),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10)),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Confirmar Nueva Contraseña
                    const Text('Confirmar Nueva Contraseña *',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: confirmPwController,
                      obscureText: obscureConfirm,
                      decoration: InputDecoration(
                        hintText: 'Repite la nueva contraseña',
                        prefixIcon: const Icon(
                            Icons.check_circle_outline_rounded,
                            size: 20),
                        suffixIcon: IconButton(
                          icon: Icon(
                              obscureConfirm
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 20),
                          onPressed: () => setModalState(
                              () => obscureConfirm = !obscureConfirm),
                        ),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10)),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                      ),
                    ),
                  ],
                  if (errorMessage != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline_rounded,
                              color: Colors.red, size: 16),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              errorMessage!,
                              style: const TextStyle(
                                  color: Colors.red, fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSubmitting
                    ? null
                    : () {
                        if (step == 2) {
                          setModalState(() {
                            step = 1;
                            errorMessage = null;
                          });
                        } else {
                          Navigator.of(ctx).pop();
                        }
                      },
                style: TextButton.styleFrom(
                    backgroundColor: isDark
                        ? const Color(0xFF253238)
                        : const Color(0xFFF1F3F3),
                    foregroundColor:
                        isDark ? Colors.white : const Color(0xFF102027),
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 22, vertical: 10)),
                child: Text(step == 2 ? 'Atrás' : 'Cancelar',
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 12)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryColor,
                  foregroundColor: ThemeService.onColor(primaryColor),
                  disabledBackgroundColor: primaryColor.withValues(alpha: 0.36),
                  disabledForegroundColor:
                      ThemeService.onColor(primaryColor).withValues(alpha: 0.72),
                  shape: const StadiumBorder(),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
                ),
                onPressed: isSubmitting
                    ? null
                    : () async {
                        if (step == 1) {
                          // PASO 1: Enviar código al correo usando el endpoint que funciona al 100%
                          setModalState(() {
                            isSubmitting = true;
                            errorMessage = null;
                          });

                          try {
                            final msg =
                                await AuthService.forgotPassword(user.email);
                            setModalState(() {
                              step = 2;
                              isSubmitting = false;
                            });

                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                AppSnackBar(
                                  content: Row(
                                    children: [
                                      const Icon(Icons.mark_email_read_rounded,
                                          color: Colors.white, size: 20),
                                      const SizedBox(width: 10),
                                      Expanded(child: Text(msg)),
                                    ],
                                  ),
                                  backgroundColor:
                                      ThemeService.primaryColor(context),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                          } catch (e) {
                            setModalState(() {
                              isSubmitting = false;
                              errorMessage =
                                  e.toString().replaceAll('Exception: ', '');
                            });
                          }
                        } else {
                          // PASO 2: Confirmar código y aplicar nueva contraseña usando resetPassword
                          final code = codeController.text.trim();
                          final newPw = newPwController.text.trim();
                          final confirmPw = confirmPwController.text.trim();

                          if (code.isEmpty) {
                            setModalState(() => errorMessage =
                                'Ingresa el código que te enviamos al correo.');
                            return;
                          }
                          if (newPw.length < 8) {
                            setModalState(() => errorMessage =
                                'La nueva contraseña debe tener al menos 8 caracteres.');
                            return;
                          }
                          if (!RegExp(r'[A-Z]').hasMatch(newPw)) {
                            setModalState(() => errorMessage =
                                'Debe incluir al menos una letra mayúscula (A-Z).');
                            return;
                          }
                          if (!RegExp(r'[a-z]').hasMatch(newPw)) {
                            setModalState(() => errorMessage =
                                'Debe incluir al menos una letra minúscula (a-z).');
                            return;
                          }
                          if (!RegExp(r'\d').hasMatch(newPw)) {
                            setModalState(() => errorMessage =
                                'Debe incluir al menos un número (0-9).');
                            return;
                          }
                          if (!RegExp(r'[!@#$%^&*(),.?":{}|<>_\-+=\[\]\\/;~`]')
                              .hasMatch(newPw)) {
                            setModalState(() => errorMessage =
                                'Debe incluir al menos un símbolo especial (!@#\$%- o _).');
                            return;
                          }
                          if (newPw != confirmPw) {
                            setModalState(() => errorMessage =
                                'Las nuevas contraseñas no coinciden.');
                            return;
                          }

                          setModalState(() {
                            isSubmitting = true;
                            errorMessage = null;
                          });

                          try {
                            final msg = await AuthService.resetPassword(
                              email: user.email.trim().toLowerCase(),
                              code: code,
                              newPassword: newPw,
                            );

                            if (context.mounted) {
                              Navigator.of(ctx).pop();
                              await StorageService.clearSession();
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  AppSnackBar(
                                    content: Row(
                                      children: [
                                        const Icon(Icons.check_circle_rounded,
                                            color: Colors.white, size: 20),
                                        const SizedBox(width: 10),
                                        Expanded(
                                            child: Text(
                                                '$msg Inicia sesión con tu nueva contraseña.')),
                                      ],
                                    ),
                                    backgroundColor: Colors.green,
                                    behavior: SnackBarBehavior.floating,
                                    duration: const Duration(seconds: 4),
                                  ),
                                );
                                Navigator.of(context, rootNavigator: true)
                                    .pushAndRemoveUntil(
                                  MaterialPageRoute(
                                      builder: (_) => const LoginScreen()),
                                  (route) => false,
                                );
                              }
                            }
                          } catch (e) {
                            setModalState(() {
                              isSubmitting = false;
                              errorMessage =
                                  e.toString().replaceAll('Exception: ', '');
                            });
                          }
                        }
                      },
                child: isSubmitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2),
                      )
                    : Text(
                        step == 1
                            ? 'Enviar C\u00f3digo'
                            : 'Actualizar contrase\u00f1a',
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 12)),
              ),
            ],
          );
        },
      ),
    );
  }

  // --- DIÁLOGO DE CAMBIO DE CORREO ELECTRÓNICO (PASO 1: ENVIAR OTP -> PASO 2: CONFIRMAR) ---
  Future<void> _showChangeEmailDialog(UserModel user,
      [BuildContext? sourceContext]) async {
    final dialogContext = sourceContext ?? context;
    final newEmailController = TextEditingController();
    final otpController = TextEditingController();
    int step = 1;
    bool isSubmitting = false;
    String? currentError;

    await showDialog(
      context: dialogContext,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final primaryColor = ThemeService.primaryColor(context);

          return AlertDialog(
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            titlePadding: const EdgeInsets.fromLTRB(16, 14, 10, 4),
            contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            actionsPadding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
            actionsAlignment: MainAxisAlignment.spaceBetween,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            backgroundColor: ThemeService.cardBg(context),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: (step == 1 ? primaryColor : Colors.green)
                        .withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    step == 1
                        ? Icons.mail_outline_rounded
                        : Icons.lock_clock_rounded,
                    color: step == 1 ? primaryColor : Colors.green,
                    size: 19,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    step == 1 ? 'Cambiar correo' : 'Verificar código',
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  constraints:
                      const BoxConstraints.tightFor(width: 34, height: 34),
                  padding: EdgeInsets.zero,
                  onPressed:
                      isSubmitting ? null : () => Navigator.of(ctx).pop(),
                  icon: Icon(Icons.close_rounded,
                      size: 18,
                      color: isDark
                          ? const Color(0xFFB3C0C8)
                          : const Color(0xFF52636B)),
                  style: IconButton.styleFrom(
                      backgroundColor: isDark
                          ? const Color(0xFF253238)
                          : const Color(0xFFF1F3F3),
                      shape: const CircleBorder()),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (step == 1) ...[
                    Text(
                      'Correo actual registrado',
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Tarjeta de Correo Actual (Solo lectura - mismo diseño)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF172127)
                            : const Color(0xFFF1F4F4),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: primaryColor, width: .9),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.mail_outline_rounded,
                              size: 18, color: primaryColor),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              user.email,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF0F172A),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Icon(Icons.check_circle_outline_rounded,
                              size: 17, color: primaryColor),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Nuevo Correo
                    const Text(
                      'Nuevo correo electrónico *',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: newEmailController,
                      keyboardType: TextInputType.emailAddress,
                      style: TextStyle(
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                        fontSize: 13,
                      ),
                      decoration: InputDecoration(
                        hintText: 'nuevo@empresa.com',
                        hintStyle: TextStyle(
                          fontSize: 12.5,
                          color: isDark
                              ? const Color(0xFF64748B)
                              : const Color(0xFF94A3B8),
                        ),
                        prefixIcon: Icon(Icons.alternate_email_rounded,
                            size: 19, color: primaryColor),
                        filled: true,
                        fillColor: isDark
                            ? const Color(0xFF172127)
                            : const Color(0xFFF1F4F4),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(
                            color: isDark
                                ? const Color(0xFF33464D)
                                : const Color(0xFFCED8DA),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(
                            color: isDark
                                ? const Color(0xFF33464D)
                                : const Color(0xFFCED8DA),
                          ),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide:
                              BorderSide(color: primaryColor, width: 1.3),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 11),
                      ),
                    ),
                  ] else ...[
                    Text(
                      'Ingresa el código de 6 dígitos enviado a:\n${newEmailController.text.trim().toLowerCase()}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Campo Código OTP
                    Center(
                      child: SizedBox(
                        width: 220,
                        child: TextField(
                          controller: otpController,
                          keyboardType: TextInputType.number,
                          maxLength: 6,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 6,
                          ),
                          decoration: InputDecoration(
                            hintText: '000000',
                            counterText: '',
                            filled: true,
                            fillColor: isDark
                                ? const Color(0xFF172127)
                                : const Color(0xFFF1F4F4),
                            border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14)),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide:
                                  BorderSide(color: primaryColor, width: 1.5),
                            ),
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        icon: const Icon(Icons.replay_rounded, size: 15),
                        label: const Text('Reenviar código',
                            style: TextStyle(fontSize: 11.5)),
                        onPressed: isSubmitting
                            ? null
                            : () async {
                                final email = newEmailController.text
                                    .trim()
                                    .toLowerCase();
                                setModalState(() => isSubmitting = true);
                                try {
                                  await AuthService.requestEmailChange(email);
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const AppSnackBar(
                                        content: Text(
                                            'Código reenviado exitosamente.'),
                                        backgroundColor: Colors.green,
                                      ),
                                    );
                                  }
                                } catch (e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      AppSnackBar(
                                          content: Text('Error: $e'),
                                          backgroundColor: Colors.red),
                                    );
                                  }
                                } finally {
                                  setModalState(() => isSubmitting = false);
                                }
                              },
                      ),
                    ),
                  ],
                  if (currentError != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline_rounded,
                              color: Colors.red, size: 16),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              currentError!,
                              style: const TextStyle(
                                  color: Colors.red, fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSubmitting
                    ? null
                    : () {
                        if (step == 2) {
                          setModalState(() {
                            step = 1;
                            currentError = null;
                          });
                        } else {
                          Navigator.of(ctx).pop();
                        }
                      },
                style: TextButton.styleFrom(
                    backgroundColor: isDark
                        ? const Color(0xFF253238)
                        : const Color(0xFFF1F3F3),
                    foregroundColor:
                        isDark ? Colors.white : const Color(0xFF102027),
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 22, vertical: 10)),
                child: Text(step == 2 ? 'Atrás' : 'Cancelar',
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 12)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryColor,
                  foregroundColor: ThemeService.onColor(primaryColor),
                  disabledBackgroundColor: primaryColor.withValues(alpha: 0.36),
                  disabledForegroundColor:
                      ThemeService.onColor(primaryColor).withValues(alpha: 0.72),
                  shape: const StadiumBorder(),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
                ),
                onPressed: isSubmitting
                    ? null
                    : () async {
                        final newEmail =
                            newEmailController.text.trim().toLowerCase();

                        if (step == 1) {
                          // Validaciones Paso 1
                          if (newEmail.isEmpty) {
                            setModalState(() => currentError =
                                'Ingresa el nuevo correo electrónico.');
                            return;
                          }
                          final emailRegex = RegExp(
                              r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$');
                          if (!emailRegex.hasMatch(newEmail)) {
                            setModalState(() => currentError =
                                'Ingresa un correo electrónico válido.');
                            return;
                          }
                          if (newEmail == user.email.toLowerCase()) {
                            setModalState(() => currentError =
                                'El nuevo correo no puede ser igual al actual.');
                            return;
                          }

                          setModalState(() {
                            isSubmitting = true;
                            currentError = null;
                          });

                          try {
                            final res =
                                await AuthService.requestEmailChange(newEmail);
                            setModalState(() {
                              step = 2;
                              isSubmitting = false;
                            });
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                AppSnackBar(
                                  content: Text(res['message']?.toString() ??
                                      'Código de 6 dígitos enviado a $newEmail. Revisa tu correo.'),
                                  backgroundColor:
                                      ThemeService.primaryColor(context),
                                  behavior: SnackBarBehavior.floating,
                                  duration: const Duration(seconds: 4),
                                ),
                              );
                            }
                          } catch (e) {
                            setModalState(() {
                              isSubmitting = false;
                              currentError =
                                  e.toString().replaceAll('Exception: ', '');
                            });
                          }
                        } else {
                          // Validaciones Paso 2
                          final code = otpController.text.trim();
                          if (code.length != 6) {
                            setModalState(() => currentError =
                                'El código debe tener exactamente 6 dígitos.');
                            return;
                          }

                          setModalState(() {
                            isSubmitting = true;
                            currentError = null;
                          });

                          try {
                            final updated =
                                await AuthService.confirmEmailChange(
                              newEmail: newEmail,
                              code: code,
                            );

                            if (context.mounted) {
                              Navigator.of(ctx).pop();
                              setState(() {});
                              _refreshProfile();
                              ScaffoldMessenger.of(context).showSnackBar(
                                AppSnackBar(
                                  content: Text(
                                      '¡Correo actualizado con éxito a ${updated.email}!'),
                                  backgroundColor: Colors.green,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                          } catch (e) {
                            setModalState(() {
                              isSubmitting = false;
                              currentError =
                                  e.toString().replaceAll('Exception: ', '');
                            });
                          }
                        }
                      },
                child: isSubmitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2),
                      )
                    : Text(
                        step == 1 ? 'Enviar Código' : 'Confirmar cambio',
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 12),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _handleLogout([BuildContext? sourceContext]) async {
    final dialogContext = sourceContext ?? context;
    final confirm = await showDialog<bool>(
      context: dialogContext,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('¿Cerrar sesión?'),
        content: const Text('¿Deseas salir de tu cuenta institucional?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cerrar Sesión',
                style: TextStyle(
                    color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirm != true || !dialogContext.mounted) return;

    // Redirección inmediata y segura al Login usando el navigatorKey global sin bloqueos
    final nav = StorageService.navigatorKey.currentState ??
        Navigator.of(dialogContext, rootNavigator: true);
    nav.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (route) => false,
    );

    // Limpieza de sesión en segundo plano sin congelar la interfaz
    try {
      await AuthService.logout().timeout(const Duration(seconds: 2));
    } catch (_) {}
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
        final primaryColor = ThemeService.primaryColor(context);

        const darkSlate = Color(0xFF0F172A);

        return ValueListenableBuilder<UserModel?>(
          valueListenable: StorageService.currentUserNotifier,
          builder: (context, user, _) {
            if (user == null) {
              return const Center(child: CircularProgressIndicator());
            }

            final roleDisplayName = user.role.displayName;

            return Scaffold(
              backgroundColor: hasWallpaper
                  ? Colors.transparent
                  : ThemeService.scaffoldBg(context),
              body: SafeArea(
                top: true,
                bottom: false,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Responsive.constrained(
                    context,
                    maxTabletWidth: 680,
                    child: Column(
                      children: [
                        if (user.role == UserRole.ADMIN_EVENTO)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
                            child: DashboardUserHeader(user: user),
                          )
                        else Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 15),
                          decoration: BoxDecoration(
                            color: _cardBg(context),
                            border: Border(
                                bottom:
                                    BorderSide(color: _cardBorder(context))),
                          ),
                          child: Row(children: [
                            AppCachedAvatar(
                                imageUrl: user.photoUrl,
                                name: user.fullName,
                                size: 44,
                                backgroundColor:
                                    primaryColor.withValues(alpha: 0.18),
                                textColor: primaryColor),
                            const SizedBox(width: 9),
                            Expanded(
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(minHeight: 20),
                                    child: Text(
                                      user.fullName,
                                      style: TextStyle(
                                        color: isDark ? Colors.white : darkSlate,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  Text(
                                      user.position?.isNotEmpty == true
                                          ? user.position!
                                          : 'Colaborador',
                                      softWrap: true,
                                      style: TextStyle(
                                          color: isDark
                                              ? const Color(0xFF94A3B8)
                                              : const Color(0xFF64748B),
                                          fontSize: 12)),
                                ])),
                            ValueListenableBuilder<bool>(
                                valueListenable:
                                    ConnectivityService.isOnlineNotifier,
                                builder: (context, online, _) => Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 13, vertical: 6),
                                      decoration: BoxDecoration(
                                          color: online
                                              ? const Color(0xFFD2F3E2)
                                              : const Color(0xFFFCE2E2),
                                          borderRadius:
                                              BorderRadius.circular(18)),
                                      child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(Icons.circle,
                                                size: 8,
                                                color: online
                                                    ? const Color(0xFF18794E)
                                                    : Colors.red),
                                            const SizedBox(width: 5),
                                            Text(
                                                online ? 'En línea' : 'Offline',
                                                style: TextStyle(
                                                    color: online
                                                        ? const Color(
                                                            0xFF155D42)
                                                        : Colors.red.shade800,
                                                    fontSize: 12,
                                                    fontWeight:
                                                        FontWeight.w600))
                                          ]),
                                    )),
                          ]),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 14, bottom: 12),
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: IconButton(
                              tooltip: 'Notificaciones y ajustes',
                              onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                      builder: (_) =>
                                          _buildProfileSettingsScreen(user))),
                              icon: Icon(Icons.settings_outlined,
                                  color: isDark ? Colors.white : darkSlate),
                              style: IconButton.styleFrom(
                                  backgroundColor:
                                      ThemeService.containerColor(context)
                                          .withValues(alpha: 0.5)),
                            ),
                          ),
                        ),

                        // ==========================================
                        // 1. SECCIÓN SUPERIOR: AVATAR, NOMBRE Y ROL
                        // ==========================================
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 22),
                          decoration: BoxDecoration(
                              color: _cardBg(context),
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(
                                  color: _cardBorder(context), width: 1.2)),
                          child: Center(
                            child: Column(
                              children: [
                                // Avatar y botón para cambiar la foto.
                                Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    GestureDetector(
                                      onTap: () => _openPhotoViewer(user),
                                      child: Hero(
                                        tag: user.photoUrl != null &&
                                                user.photoUrl!.isNotEmpty
                                            ? 'profile_photo_${user.photoUrl}'
                                            : 'profile_avatar_placeholder',
                                        child: AppCachedAvatar(
                                          imageUrl: user.photoUrl,
                                          name: user.fullName,
                                          size: 92,
                                          backgroundColor: isDark
                                              ? const Color(0xFF16202A)
                                              : const Color(0xFFE2E8F0),
                                          textColor: isDark
                                              ? Colors.white
                                              : ThemeService.primaryColor(
                                                  context),
                                        ),
                                      ),
                                    ),

                                    // Botón de cámara inferior derecho (Cámara / Galería)
                                    Positioned(
                                      bottom: 0,
                                      right: 0,
                                      child: GestureDetector(
                                        onTap: _showPhotoOptions,
                                        child: Container(
                                          padding: const EdgeInsets.all(7),
                                          decoration: BoxDecoration(
                                            color: ThemeService.primaryColor(
                                                context),
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: _cardBg(context),
                                              width: 2.5,
                                            ),
                                          ),
                                          child: Icon(
                                              Icons.camera_alt_rounded,
                                              size: 14,
                                              color: ThemeService.onPrimaryColor(
                                                  context)),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 14),

                                // Nombre de Usuario
                                Text(
                                  user.fullName,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: -0.2,
                                    color: isDark ? Colors.white : darkSlate,
                                  ),
                                ),
                                const SizedBox(height: 3),

                                // Correo Electrónico
                                Text(
                                  user.email,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF64748B),
                                  ),
                                ),
                                const SizedBox(height: 10),

                                // Badge de Rol Institucional
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: ThemeService.containerColor(context)
                                        .withValues(alpha: 0.55),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color:
                                          primaryColor.withValues(alpha: 0.35),
                                      width: 1,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.person_outline_rounded,
                                          size: 13, color: primaryColor),
                                      const SizedBox(width: 5),
                                      Text(
                                        roleDisplayName,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: primaryColor,
                                          letterSpacing: 0.6,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                        const SizedBox(height: 18),
                        Align(
                            alignment: Alignment.centerLeft,
                            child: Text('Información',
                                style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: isDark ? Colors.white : darkSlate))),
                        const SizedBox(height: 8),

                        // ==========================================
                        // 2. TARJETA: INFORMACIÓN INSTITUCIONAL
                        // ==========================================
                        _buildProfileInformationCard(context, user),

                        const SizedBox(height: 18),
                        Align(
                            alignment: Alignment.centerLeft,
                            child: Text('Personalización',
                                style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: isDark ? Colors.white : darkSlate))),
                        const SizedBox(height: 8),

                        // ==========================================
                        // 3. TARJETA: TEMA Y APARIENCIA (ESTILO MOCKUP)
                        // ==========================================
                        _buildProfileThemeCard(context, isDark),

                        const SizedBox(height: 16),
                      ],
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

  /// Tarjeta de Tema y Apariencia unificada según captura oficial
  Widget _buildProfileSettingsScreen(UserModel user) {
    return _ProfileSettingsScreen(
      email: user.email,
      onChangePassword: (settingsContext) =>
          _showChangePasswordDialog(user, settingsContext),
      onChangeEmail: (settingsContext) =>
          _showChangeEmailDialog(user, settingsContext),
      onLogout: (settingsContext) => _handleLogout(settingsContext),
    );
  }

  Widget _buildProfileInformationCard(BuildContext context, UserModel user) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = ThemeService.primaryColor(context);
    final muted = isDark ? const Color(0xFFB5C0C8) : const Color(0xFF536273);
    final rows = <Widget>[
      _profileInformationRow(
          context,
          Icons.badge_outlined,
          'Documento',
          user.documentNumber?.isNotEmpty == true
              ? '${_getDocumentLabel(user.documentNumber)}  ${user.documentNumber}'
              : 'Agregar documento',
          () => _showEditDocumentDialog(user),
          primary,
          muted),
      _profileInformationRow(
          context,
          Icons.call_outlined,
          'Teléfono',
          user.phoneNumber?.isNotEmpty == true
              ? _formatStoredPhoneForDisplay(user.phoneNumber!)
              : 'Agregar teléfono',
          () => _showEditPhoneDialog(user),
          primary,
          muted),
      _profileInformationRow(
          context,
          Icons.work_outline_rounded,
          'Rol en la oficina',
          () {
            final normalized = _normalizeOfficeRole(user.position, user: user);
            return normalized.isNotEmpty ? normalized : 'Sin asignar';
          }(),
          () => _showEditOfficeDialog(user),
          primary,
          muted),
      _profileInformationRow(
          context,
          Icons.apartment_rounded,
          'Oficina',
          _selectedOfficeLocation.isNotEmpty &&
                  _selectedOfficeModality.isNotEmpty
              ? '$_selectedOfficeLocation · $_selectedOfficeModality'
              : _selectedOfficeLocation.isNotEmpty
                  ? _selectedOfficeLocation
                  : _selectedOfficeModality.isNotEmpty
                      ? _selectedOfficeModality
                      : 'Seleccionar oficina',
          () => _showEditOfficeLocationDialog(user),
          primary,
          muted),
      _profileInformationRow(
          context,
          Icons.wc_rounded,
          'Género',
          user.gender == 'FEMENINO'
              ? 'Femenino'
              : user.gender == 'MASCULINO'
                  ? 'Masculino'
                  : 'Seleccionar género',
          () => _showEditGenderDialog(user),
          primary,
          muted),
    ];

    return Container(
      decoration: BoxDecoration(
          color: _cardBg(context),
          border: Border.all(color: _cardBorder(context), width: 1.1),
          borderRadius: BorderRadius.circular(20)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(19),
        child: Column(children: [
          for (var i = 0; i < rows.length; i++) ...[
            rows[i],
            if (i < rows.length - 1)
              Divider(height: 1, thickness: 1, color: _cardBorder(context)),
          ],
        ]),
      ),
    );
  }

  Widget _profileInformationRow(
      BuildContext context,
      IconData icon,
      String label,
      String value,
      VoidCallback onTap,
      Color primary,
      Color muted) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(children: [
          Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                  color: ThemeService.containerColor(context)
                      .withValues(alpha: 0.48),
                  shape: BoxShape.circle),
              child: Icon(icon, size: 18, color: primary)),
          const SizedBox(width: 14),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(label, style: TextStyle(fontSize: 11, color: muted)),
                const SizedBox(height: 3),
                Text(value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color:
                            isDark ? Colors.white : const Color(0xFF111827))),
              ])),
        ]),
      ),
    );
  }

  Widget _buildProfileThemeCard(BuildContext context, bool isDark) {
    final textColor = isDark ? Colors.white : const Color(0xFF111827);
    final mutedColor =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final primary = ThemeService.primaryColor(context);
    return AnimatedBuilder(
      animation: Listenable.merge(
          [ThemeService.themeModeNotifier, ThemeService.accentColorNotifier]),
      builder: (context, _) {
        final selected = ThemeService.currentAccent;
        return Container(
          decoration: BoxDecoration(
              color: _cardBg(context),
              border: Border.all(color: _cardBorder(context), width: 1.1),
              borderRadius: BorderRadius.circular(20)),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(children: [
                Icon(Icons.palette_outlined, color: primary, size: 18),
                const SizedBox(width: 8),
                Expanded(
                    child: Text('Tema de la app',
                        style: TextStyle(
                            color: textColor,
                            fontSize: 14,
                            fontWeight: FontWeight.w700))),
                Text(
                    selected.displayName
                        .toLowerCase()
                        .split(' ')
                        .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
                        .join(' '),
                    style: TextStyle(color: mutedColor, fontSize: 11)),
              ]),
            ),
            SizedBox(
              height: 52,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                itemCount: AppAccentColor.values.length + 1,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    final darkSelected =
                        ThemeService.themeModeNotifier.value == ThemeMode.dark;
                    return Tooltip(
                      message: 'Tema oscuro',
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () {
                          ThemeService.setThemeMode(ThemeMode.dark);
                          unawaited(_syncThemePreferenceToBackend());
                        },
                        child: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color:
                                  darkSelected ? primary : Colors.transparent,
                              width: 2,
                            ),
                          ),
                          child: Center(
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: const Color(0xFF111827),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.grey.withValues(alpha: 0.45),
                                ),
                              ),
                              child: Icon(
                                darkSelected
                                    ? Icons.dark_mode_rounded
                                    : Icons.nightlight_round,
                                size: 18,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  }
                  final item = AppAccentColor.values[index - 1];
                  final chosen = item == selected;
                  return InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () {
                      ThemeService.setAccentColor(item);
                      unawaited(_syncThemePreferenceToBackend());
                    },
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                              color: chosen ? primary : Colors.transparent,
                              width: 2)),
                      child: Center(
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: item.accentSample,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.grey.withValues(alpha: 0.35),
                              width: 1,
                            ),
                          ),
                          child: chosen
                              ? Icon(Icons.check_rounded,
                                  size: 18,
                                  color: item.accentSample.computeLuminance() >
                                          0.48
                                      ? const Color(0xFF102027)
                                      : Colors.white)
                              : null,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
            Divider(height: 1, color: _cardBorder(context)),
            ValueListenableBuilder<WallpaperItem>(
              valueListenable: WallpaperService.wallpaperNotifier,
              builder: (context, wallpaper, _) => InkWell(
                onTap: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const WallpaperScreen())),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Row(children: [
                    Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                            color: ThemeService.containerColor(context)
                                .withValues(alpha: 0.48),
                            shape: BoxShape.circle),
                        child: Icon(Icons.wallpaper_outlined,
                            color: primary, size: 18)),
                    const SizedBox(width: 14),
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text('Fondo de pantalla',
                              style: TextStyle(
                                  color: textColor,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text(
                              wallpaper.hasWallpaper
                                  ? wallpaper.title
                                  : 'Predeterminado',
                              style:
                                  TextStyle(color: mutedColor, fontSize: 11)),
                        ])),
                    TextButton.icon(
                      onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => const WallpaperScreen())),
                      icon: Icon(Icons.add_photo_alternate_outlined,
                          size: 15, color: primary),
                      label: Text(
                          wallpaper.hasWallpaper ? 'Cambiar' : 'Agregar',
                          style: TextStyle(
                              color: primary,
                              fontSize: 11,
                              fontWeight: FontWeight.w600)),
                      style: TextButton.styleFrom(
                          backgroundColor: ThemeService.containerColor(context)
                              .withValues(alpha: 0.35),
                          padding: const EdgeInsets.symmetric(horizontal: 11)),
                    ),
                  ]),
                ),
              ),
            ),
          ]),
        );
      },
    );
  }
}

class _ProfileSettingsScreen extends StatefulWidget {
  final String email;
  final Future<void> Function(BuildContext context) onChangePassword;
  final Future<void> Function(BuildContext context) onChangeEmail;
  final Future<void> Function(BuildContext context) onLogout;

  const _ProfileSettingsScreen({
    required this.email,
    required this.onChangePassword,
    required this.onChangeEmail,
    required this.onLogout,
  });

  @override
  State<_ProfileSettingsScreen> createState() => _ProfileSettingsScreenState();
}

class _ProfileSettingsScreenState extends State<_ProfileSettingsScreen> {
  static const _alertToneOptions = <Map<String, Object>>[
    {
      'id': 'institucional',
      'title': 'Brisa (Predeterminado)',
      'subtitle': 'Tono suave de la app',
      'icon': Icons.volume_up_rounded,
    },
    {
      'id': 'campana_suave',
      'title': 'Campana suave',
      'subtitle': 'Acorde cálido y breve',
      'icon': Icons.notifications_active_outlined,
    },
    {
      'id': 'alarma_energizada',
      'title': 'Pulso digital',
      'subtitle': 'Alerta clara de dos notas',
      'icon': Icons.multitrack_audio_rounded,
    },
    {
      'id': 'sistema',
      'title': 'Eco cristal',
      'subtitle': 'Timbre limpio y nítido',
      'icon': Icons.doorbell_outlined,
    },
    {
      'id': 'silencio',
      'title': 'Silencio',
      'subtitle': 'Solo vibración y aviso visual',
      'icon': Icons.notifications_off_outlined,
    },
  ];

  bool _notificationsEnabled = true;
  bool _vibrationEnabled = true;
  String _selectedAlertTone = 'institucional';
  bool _isSoundExpanded = false;
  int _cacheBytes = 0;
  bool _isCalculatingCache = true;
  bool _isClearingCache = false;
  Timer? _alertRescheduleTimer;
  bool _hasPendingAlertReschedule = false;

  @override
  void initState() {
    super.initState();
    NotificationService.isMutedNotifier.addListener(_syncNotificationSwitch);
    _notificationsEnabled = !NotificationService.isMutedNotifier.value;
    SharedPreferences.getInstance().then((prefs) {
      if (mounted) {
        setState(() {
          _notificationsEnabled =
              !(prefs.getBool('notifications_muted_v1') ?? false);
          _vibrationEnabled = prefs.getBool('notif_haptic_enabled') ?? true;
          _selectedAlertTone =
              prefs.getString('notif_alert_tone') ?? 'institucional';
        });
      }
    });
    _calculateAppCacheSize();
  }

  @override
  void dispose() {
    _alertRescheduleTimer?.cancel();
    if (_hasPendingAlertReschedule) {
      _hasPendingAlertReschedule = false;
      unawaited(_applyScheduledNotificationPreferences());
    }
    NotificationService.isMutedNotifier.removeListener(_syncNotificationSwitch);
    NotificationService.stopAudioPreview();
    super.dispose();
  }

  void _syncNotificationSwitch() {
    if (mounted) {
      setState(() =>
          _notificationsEnabled = !NotificationService.isMutedNotifier.value);
    }
  }

  Future<void> _setNotificationsEnabled(bool enabled) async {
    setState(() => _notificationsEnabled = enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('notifications_muted_v1', !enabled);
    NotificationService.isMutedNotifier.value = !enabled;
    if (enabled) {
      await NotificationService.scheduleAllAttendanceReminders();
    } else {
      await NotificationService.cancelAll();
    }
  }

  String _alertToneTitle(String tone) {
    final option = _alertToneOptions.firstWhere(
      (option) => option['id'] == tone,
      orElse: () => _alertToneOptions.first,
    );
    return option['title'] as String;
  }

  void _scheduleDebouncedAlertReschedule() {
    _hasPendingAlertReschedule = true;
    _alertRescheduleTimer?.cancel();
    _alertRescheduleTimer = Timer(const Duration(milliseconds: 600), () {
      _hasPendingAlertReschedule = false;
      unawaited(_applyScheduledNotificationPreferences());
    });
  }

  Future<void> _applyScheduledNotificationPreferences() async {
    if (!_notificationsEnabled) return;
    final prefs = await SharedPreferences.getInstance();
    await NotificationService.scheduleAllAttendanceReminders();
    await NotificationService.syncEventSettings(
      eventsEnabled: prefs.getBool('notif_events') ?? true,
      closeEnabled: prefs.getBool('notif_event_close') ?? true,
      events: EventService.eventsNotifier.value,
    );
  }

  Future<void> _setAlertTone(String tone) async {
    setState(() => _selectedAlertTone = tone);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('notif_alert_tone', tone);
    await NotificationService.reloadPreferences();

    if (tone == 'silencio') {
      await NotificationService.stopAudioPreview();
    } else {
      await NotificationService.previewTone(tone);
    }

    if (_notificationsEnabled) {
      _scheduleDebouncedAlertReschedule();
    }
  }

  Future<void> _setVibrationEnabled(bool enabled) async {
    setState(() => _vibrationEnabled = enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('notif_haptic_enabled', enabled);
    await NotificationService.reloadPreferences();

    if (enabled) HapticFeedback.selectionClick();
    if (_notificationsEnabled) {
      _scheduleDebouncedAlertReschedule();
    }
  }

  Widget _buildAlertToneOption({
    required Map<String, Object> tone,
    required Color primary,
    required Color textColor,
    required Color mutedTextColor,
    required Color borderColor,
    required Color cardColor,
  }) {
    final id = tone['id']! as String;
    final selected = id == _selectedAlertTone;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: () => _setAlertTone(id),
        child: Container(
          constraints: const BoxConstraints(minHeight: 43),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? primary.withValues(alpha: .06) : cardColor,
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: selected ? primary : borderColor,
              width: selected ? 1.2 : .8,
            ),
          ),
          child: Row(
            children: [
              Icon(tone['icon']! as IconData, color: primary, size: 17),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      tone['title']! as String,
                      style: TextStyle(
                        color: textColor,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      tone['subtitle']! as String,
                      style: TextStyle(color: mutedTextColor, fontSize: 9.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected ? primary : mutedTextColor,
                size: 17,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<int> _getDirectorySize(Directory dir) async {
    int total = 0;
    try {
      if (!await dir.exists()) return 0;
      await for (final entity
          in dir.list(recursive: true, followLinks: false)) {
        if (entity is File) {
          try {
            total += await entity.length();
          } catch (_) {}
        }
      }
    } catch (_) {}
    return total;
  }

  Future<void> _clearDirectoryContents(Directory dir) async {
    try {
      if (!await dir.exists()) return;
      await for (final entity in dir.list(followLinks: false)) {
        // DefaultCacheManager ya limpió esta carpeta y puede estar
        // escribiendo fotos nuevas mientras se eliminan los temporales.
        if (entity.path.split(Platform.pathSeparator).last == 'libCachedImageData') {
          continue;
        }
        try {
          await entity.delete(recursive: true);
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<void> _calculateAppCacheSize() async {
    if (mounted) setState(() => _isCalculatingCache = true);
    int totalBytes = 0;

    try {
      totalBytes += PaintingBinding.instance.imageCache.currentSizeBytes;
    } catch (_) {}

    if (!kIsWeb) {
      final visitedPaths = <String>{};

      try {
        final tempDir = await getTemporaryDirectory();
        if (visitedPaths.add(tempDir.path)) {
          totalBytes += await _getDirectorySize(tempDir);
        }
      } catch (_) {}

      try {
        final appCacheDir = await getApplicationCacheDirectory();
        if (visitedPaths.add(appCacheDir.path)) {
          totalBytes += await _getDirectorySize(appCacheDir);
        }
      } catch (_) {}
    }

    if (mounted) {
      setState(() {
        _cacheBytes = totalBytes;
        _isCalculatingCache = false;
      });
    }
  }

  String _formatCacheSize(int bytes) {
    if (bytes <= 0) return '0.0 MB en uso';
    final mb = bytes / (1024 * 1024);
    if (mb < 0.1) {
      final kb = bytes / 1024;
      if (kb < 1) return '0.0 MB en uso';
      return '${kb.toStringAsFixed(1)} KB en uso';
    }
    return '${mb.toStringAsFixed(1)} MB en uso';
  }

  Future<void> _clearAppCache() async {
    if (_isClearingCache) return;
    setState(() => _isClearingCache = true);

    try {
      // 1. Limpiar caché de imágenes en memoria de Flutter
      PaintingBinding.instance.imageCache.clear();

      // 2. Limpiar caché de imágenes/archivos descargados (CachedNetworkImage / DefaultCacheManager)
      try {
        await DefaultCacheManager().emptyCache();
      } catch (_) {}

      // 3. Limpiar directorios temporales y de caché de la app sin tocar sesión ni preferencias
      if (!kIsWeb) {
        final visitedPaths = <String>{};

        try {
          final tempDir = await getTemporaryDirectory();
          if (visitedPaths.add(tempDir.path)) {
            await _clearDirectoryContents(tempDir);
          }
        } catch (_) {}

        try {
          final appCacheDir = await getApplicationCacheDirectory();
          if (visitedPaths.add(appCacheDir.path)) {
            await _clearDirectoryContents(appCacheDir);
          }
        } catch (_) {}
      }

      await NotificationService.clearInbox();
      await _calculateAppCacheSize();

      if (!mounted) return;
      AppToast.show(
        context,
        title: 'Caché borrada',
        subtitle: 'Se liberó el almacenamiento temporal de la app.',
        icon: Icons.cleaning_services_rounded,
        accentColor: ThemeService.primaryColor(context),
      );
    } catch (e) {
      if (!mounted) return;
      AppToast.show(
        context,
        title: 'No se pudo borrar la caché',
        subtitle: '$e',
        icon: Icons.error_outline_rounded,
        accentColor: const Color(0xFFEF4444),
      );
    } finally {
      if (mounted) {
        setState(() => _isClearingCache = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : const Color(0xFF111827);
    final mutedTextColor =
        isDark ? const Color(0xFFB3C0C8) : const Color(0xFF52636B);
    final hasWallpaper = WallpaperService.currentWallpaper.hasWallpaper;
    final pageColor =
        hasWallpaper ? Colors.transparent : ThemeService.scaffoldBg(context);
    final primary = ThemeService.primaryColor(context);
    final cardColor = hasWallpaper
        ? ThemeService.cardBg(context).withValues(alpha: .86)
        : (isDark ? const Color(0xFF111C20) : Colors.white);
    final borderColor =
        isDark ? const Color(0xFF3A4A4F) : const Color(0xFFC5D0D1);
    final iconCircleBg =
        isDark ? const Color(0xFF1C2A2F) : const Color(0xFFF1F4F4);

    Widget settingsRow(
        {required IconData icon,
        required String title,
        required String subtitle,
        required VoidCallback onTap,
        bool divider = false}) {
      return InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 81),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          decoration: divider
              ? BoxDecoration(
                  border: Border(
                      bottom: BorderSide(
                          color: isDark
                              ? const Color(0xFF33464D)
                              : const Color(0xFFD7DFE0))))
              : null,
          child: Row(children: [
            Container(
                width: 40,
                height: 40,
                decoration:
                    BoxDecoration(color: iconCircleBg, shape: BoxShape.circle),
                child: Icon(icon, color: primary, size: 19)),
            const SizedBox(width: 16),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                  Text(title,
                      style: TextStyle(
                          color: textColor,
                          fontSize: 14,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: mutedTextColor, fontSize: 11.5)),
                ])),
            Icon(Icons.chevron_right_rounded, color: primary, size: 21),
          ]),
        ),
      );
    }

    return Scaffold(
      backgroundColor: pageColor,
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: Column(children: [
          Container(
            height: 72,
            decoration: BoxDecoration(
                border:
                    Border(bottom: BorderSide(color: borderColor, width: .8))),
            padding: const EdgeInsets.symmetric(horizontal: 13),
            child: Row(children: [
              IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.arrow_back_rounded, size: 20),
                  style: IconButton.styleFrom(
                      backgroundColor: isDark
                          ? const Color(0xFF1C2A2F)
                          : const Color(0xFFF1F3F3),
                      foregroundColor: textColor,
                      fixedSize: const Size(40, 40))),
              const SizedBox(width: 12),
              Text('Ajustes',
                  style: TextStyle(
                      color: textColor,
                      fontSize: 18,
                      fontWeight: FontWeight.w700)),
            ]),
          ),
          Expanded(
              child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(13, 20, 13, 14),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight:
                      (constraints.maxHeight - 34).clamp(0, double.infinity),
                ),
                child: IntrinsicHeight(
                  child: Responsive.constrained(context,
                      maxTabletWidth: 600,
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('Cuenta y seguridad',
                                style: TextStyle(
                                    color: textColor,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700)),
                            const SizedBox(height: 9),
                            Container(
                                decoration: BoxDecoration(
                                    color: cardColor,
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(color: borderColor)),
                                child: Column(children: [
                                  settingsRow(
                                      icon: Icons.lock_outline_rounded,
                                      title: 'Cambiar contraseña',
                                      subtitle: 'Actualiza tu clave de acceso',
                                      onTap: () =>
                                          widget.onChangePassword(context),
                                      divider: true),
                                  settingsRow(
                                      icon: Icons.mail_outline_rounded,
                                      title: 'Cambiar correo electrónico',
                                      subtitle: widget.email,
                                      onTap: () =>
                                          widget.onChangeEmail(context)),
                                ])),
                            const SizedBox(height: 20),
                            Text('Preferencias',
                                style: TextStyle(
                                    color: textColor,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700)),
                            const SizedBox(height: 9),
                            Container(
                              decoration: BoxDecoration(
                                  color: cardColor,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: borderColor)),
                              child: Column(children: [
                                Container(
                                  constraints:
                                      const BoxConstraints(minHeight: 82),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 20, vertical: 13),
                                  decoration: BoxDecoration(
                                    border: Border(
                                      bottom: BorderSide(color: borderColor),
                                    ),
                                  ),
                                  child: Row(children: [
                                    Container(
                                        width: 40,
                                        height: 40,
                                        decoration: BoxDecoration(
                                            color: iconCircleBg,
                                            shape: BoxShape.circle),
                                        child: Icon(
                                            Icons.notifications_none_rounded,
                                            color: primary,
                                            size: 19)),
                                    const SizedBox(width: 16),
                                    Expanded(
                                        child: InkWell(
                                            onTap: () => Navigator.of(context)
                                                .push(MaterialPageRoute(
                                                    builder: (_) =>
                                                        const NotificationsSettingsScreen())),
                                            child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                children: [
                                                  Text('Notificaciones',
                                                      style: TextStyle(
                                                          color: textColor,
                                                          fontSize: 14,
                                                          fontWeight:
                                                              FontWeight.w600)),
                                                  const SizedBox(height: 4),
                                                  Text(
                                                      _notificationsEnabled
                                                          ? 'Activadas · Recordatorios de turno'
                                                          : 'Desactivadas',
                                                      maxLines: 2,
                                                      style: TextStyle(
                                                          color: mutedTextColor,
                                                          fontSize: 11.5)),
                                                ]))),
                                    const SizedBox(width: 8),
                                    Switch.adaptive(
                                        value: _notificationsEnabled,
                                        onChanged: _setNotificationsEnabled,
                                        activeTrackColor: primary,
                                        activeThumbColor: Colors.white),
                                  ]),
                                ),
                                InkWell(
                                  onTap: () => setState(() =>
                                      _isSoundExpanded = !_isSoundExpanded),
                                  child: Container(
                                    constraints:
                                        const BoxConstraints(minHeight: 76),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 20, vertical: 11),
                                    decoration: BoxDecoration(
                                      border: Border(
                                        bottom: BorderSide(
                                          color: borderColor,
                                          width: _isSoundExpanded ? .8 : 0,
                                        ),
                                      ),
                                    ),
                                    child: Row(children: [
                                      Container(
                                          width: 40,
                                          height: 40,
                                          decoration: BoxDecoration(
                                              color: iconCircleBg,
                                              shape: BoxShape.circle),
                                          child: Icon(Icons.music_note_rounded,
                                              color: primary, size: 19)),
                                      const SizedBox(width: 16),
                                      Expanded(
                                          child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                            Text('Sonido de notificaciones',
                                                style: TextStyle(
                                                    color: textColor,
                                                    fontSize: 14,
                                                    fontWeight:
                                                        FontWeight.w600)),
                                            const SizedBox(height: 4),
                                            Text(
                                                _alertToneTitle(
                                                    _selectedAlertTone),
                                                style: TextStyle(
                                                    color: mutedTextColor,
                                                    fontSize: 11.5)),
                                          ])),
                                      Icon(
                                        _isSoundExpanded
                                            ? Icons.keyboard_arrow_up_rounded
                                            : Icons.keyboard_arrow_down_rounded,
                                        color: primary,
                                        size: 22,
                                      ),
                                    ]),
                                  ),
                                ),
                                if (_isSoundExpanded)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                        16, 10, 16, 8),
                                    child: Column(
                                      children: _alertToneOptions
                                          .map((tone) => _buildAlertToneOption(
                                                tone: tone,
                                                primary: primary,
                                                textColor: textColor,
                                                mutedTextColor: mutedTextColor,
                                                borderColor: borderColor,
                                                cardColor: cardColor,
                                              ))
                                          .toList(),
                                    ),
                                  ),
                                Container(
                                  constraints:
                                      const BoxConstraints(minHeight: 76),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 20, vertical: 11),
                                  decoration: BoxDecoration(
                                    border: Border(
                                      top: BorderSide(color: borderColor),
                                    ),
                                  ),
                                  child: Row(children: [
                                    Container(
                                        width: 40,
                                        height: 40,
                                        decoration: BoxDecoration(
                                            color: iconCircleBg,
                                            shape: BoxShape.circle),
                                        child: Icon(Icons.vibration_rounded,
                                            color: primary, size: 19)),
                                    const SizedBox(width: 16),
                                    Expanded(
                                        child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            children: [
                                          Text('Vibración de notificaciones',
                                              style: TextStyle(
                                                  color: textColor,
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w600)),
                                          const SizedBox(height: 4),
                                          Text(
                                              _vibrationEnabled
                                                  ? 'Activada · Vibración al recibir avisos'
                                                  : 'Desactivada',
                                              maxLines: 2,
                                              style: TextStyle(
                                                  color: mutedTextColor,
                                                  fontSize: 11.5)),
                                        ])),
                                    const SizedBox(width: 8),
                                    Switch.adaptive(
                                      value: _vibrationEnabled,
                                      onChanged: _setVibrationEnabled,
                                      activeTrackColor: primary,
                                      activeThumbColor: Colors.white,
                                    ),
                                  ]),
                                ),
                                Container(
                                  decoration: BoxDecoration(
                                    border: Border(
                                      top: BorderSide(color: borderColor),
                                    ),
                                  ),
                                  child: settingsRow(
                                    icon: Icons.inbox_outlined,
                                    title: 'Ver todas las notificaciones',
                                    subtitle:
                                        'Bandeja de avisos y recordatorios',
                                    onTap: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            const NotificationsInboxScreen(),
                                      ),
                                    ),
                                  ),
                                ),
                              ]),
                            ),
                            const SizedBox(height: 20),
                            Text('Almacenamiento',
                                style: TextStyle(
                                    color: textColor,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700)),
                            const SizedBox(height: 9),
                            Container(
                              constraints: const BoxConstraints(minHeight: 98),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 20, vertical: 14),
                              decoration: BoxDecoration(
                                  color: cardColor,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: borderColor)),
                              child: Row(children: [
                                Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                        color: iconCircleBg,
                                        shape: BoxShape.circle),
                                    child: Icon(
                                        Icons.cleaning_services_outlined,
                                        color: primary,
                                        size: 19)),
                                const SizedBox(width: 16),
                                Expanded(
                                    child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                      Text('Caché de la app',
                                          style: TextStyle(
                                              color: textColor,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                              height: 1.2)),
                                      const SizedBox(height: 4),
                                      Text(
                                          _isCalculatingCache
                                              ? 'Calculando...'
                                              : _formatCacheSize(_cacheBytes),
                                          style: TextStyle(
                                              color: mutedTextColor,
                                              fontSize: 11.5,
                                              height: 1.25)),
                                    ])),
                                const SizedBox(width: 10),
                                OutlinedButton.icon(
                                  onPressed:
                                      _isClearingCache ? null : _clearAppCache,
                                  icon: _isClearingCache
                                      ? SizedBox(
                                          width: 15,
                                          height: 15,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: primary,
                                          ),
                                        )
                                      : Icon(
                                          Icons.delete_sweep_outlined,
                                          size: 17,
                                          color: primary,
                                        ),
                                  label: Text(
                                    _isClearingCache
                                        ? 'Borrando...'
                                        : 'Borrar caché',
                                    style: TextStyle(
                                      color: textColor,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: isDark
                                        ? const Color(0xFF172429)
                                        : const Color(0xFFF6F8F8),
                                    side: BorderSide(color: borderColor),
                                    shape: const StadiumBorder(),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 14, vertical: 10),
                                    minimumSize: const Size(0, 38),
                                  ),
                                ),
                              ]),
                            ),
                            const Spacer(),
                            const SizedBox(height: 24),
                            SizedBox(
                                height: 52,
                                child: ElevatedButton.icon(
                                  onPressed: () => widget.onLogout(context),
                                  icon: Icon(Icons.logout_rounded,
                                      size: 18,
                                      color: isDark
                                          ? const Color(0xFFFF8A80)
                                          : const Color(0xFFB42318)),
                                  label: Text('Cerrar sesión',
                                      style: TextStyle(
                                          color: isDark
                                              ? const Color(0xFFFF8A80)
                                              : const Color(0xFFB42318),
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13)),
                                  style: ElevatedButton.styleFrom(
                                      backgroundColor: isDark
                                          ? const Color(0xFF482523)
                                          : const Color(0xFFFFDAD6),
                                      elevation: 0,
                                      shape: const StadiumBorder()),
                                )),
                            const SizedBox(height: 24),
                          ])),
                ),
              ),
            ),
          )),
        ]),
      ),
    );
  }
}

class _GroupedDigitsFormatter extends TextInputFormatter {
  final int maxDigits;

  _GroupedDigitsFormatter({required this.maxDigits});

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length > maxDigits) return oldValue;

    final formatted = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) formatted.write('.');
      formatted.write(digits[i]);
    }
    final text = formatted.toString();
    return TextEditingValue(
        text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}

class _PhoneNumberFormatter extends TextInputFormatter {
  final int maxDigits;

  const _PhoneNumberFormatter({required this.maxDigits});

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length > maxDigits) return oldValue;
    final formatted = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i == 3 || (i == 6 && digits.length > 6)) formatted.write(' ');
      formatted.write(digits[i]);
    }
    final text = formatted.toString();
    return TextEditingValue(
        text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}
