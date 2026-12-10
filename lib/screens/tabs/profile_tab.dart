import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import '../../services/api_client.dart';
import '../../widgets/photo_viewer_dialog.dart';
import '../../widgets/app_cached_avatar.dart';
import '../wallpaper_screen.dart';
import '../login_screen.dart';
import '../notifications_settings_screen.dart';
import '../../widgets/profile_photo_cropper_dialog.dart';
import '../../widgets/app_toast.dart';

class ProfileTab extends StatefulWidget {
  const ProfileTab({super.key});

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  final ImagePicker _picker = ImagePicker();
  String _selectedOfficeModality = 'Híbrido';
  String _selectedOfficeLocation = 'Oficina Central - Piso 4';

  @override
  void initState() {
    super.initState();
    _refreshProfile();
  }

  Future<void> _refreshProfile() async {
    try {
      await AuthService.getProfile();
      final user = StorageService.currentUser;
      if (user != null) {
        final prefs = await SharedPreferences.getInstance();
        final modality = prefs.getString('office_modality_${user.id}');
        final location = prefs.getString('office_location_${user.id}');
        if (mounted) {
          setState(() {
            if (modality != null && modality.isNotEmpty) _selectedOfficeModality = modality;
            if (location != null && location.isNotEmpty) _selectedOfficeLocation = location;
          });
        }
      }
      if (mounted) {
        setState(() {});
      }
    } catch (_) {}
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
    String? department,
    String? documentNumber,
    String? phoneNumber,
    required String fieldName,
  }) async {
    try {
      final updatedUser = user.copyWith(
        position: position ?? user.position,
        department: department ?? user.department,
        documentNumber: documentNumber ?? user.documentNumber,
        phoneNumber: phoneNumber ?? user.phoneNumber,
      );

      // 1. Guardar y refrescar de inmediato en el almacenamiento y sesión local
      await StorageService.updateCurrentUser(updatedUser);

      // 2. Sincronizar en backend y base de datos
      try {
        final profileData = <String, dynamic>{
          if (position != null) 'position': position,
          if (department != null) 'department': department,
          if (documentNumber != null) 'document_number': documentNumber,
          if (phoneNumber != null) 'phone_number': phoneNumber,
        };
        final updatedFromApi = await UsersService.updateProfile(profileData);
        await StorageService.updateCurrentUser(updatedFromApi);
      } catch (err) {
        debugPrint('Error sincronizando perfil con backend: $err');
        final errStr = err.toString();
        if (errStr.contains('ya está registrado') || errStr.contains('documento')) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: const Text('El número de documento ya está registrado por otro usuario.'),
                backgroundColor: const Color(0xFFEF4444),
                behavior: SnackBarBehavior.floating,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            );
          }
          return false;
        }
      }

      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                const SizedBox(width: 10),
                Text('$fieldName actualizado exitosamente'),
              ],
            ),
            backgroundColor: const Color(0xFF10B981),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al actualizar $fieldName: $e'),
            backgroundColor: const Color(0xFFEF4444),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
      return false;
    }
  }

  Future<void> _showEditOfficeDialog(UserModel user) async {
    final controller = TextEditingController(text: user.office);
    String? selectedArea = user.area.isEmpty ? null : user.area;
    var isSaving = false;
    final primary = ThemeService.primaryColor(context);
    final areas = <String>{
      if (selectedArea != null) selectedArea!,
      'Diseño de Producto',
      'Dirección General',
      'Tecnologías de la Información (OTI)',
      'Recursos Humanos',
      'Administración y Finanzas',
      'Investigación y Desarrollo',
    }.toList();

    await showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final textColor = isDark ? Colors.white : const Color(0xFF102027);
          final muted = isDark ? const Color(0xFF9BAAB5) : const Color(0xFF52636B);
          final surface = isDark ? const Color(0xFF172127) : const Color(0xFFF1F4F4);
          final border = isDark ? const Color(0xFF33464D) : const Color(0xFFCED8DA);
          final isValid = controller.text.trim().isNotEmpty;

          Future<void> saveOfficeRole() async {
            if (!isValid || isSaving) return;
            setDialogState(() => isSaving = true);
            final success = await _updateProfileField(
              user: user,
              position: controller.text.trim(),
              department: selectedArea,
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
            insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: SingleChildScrollView(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 390),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF101A1D) : Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: border),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.16), blurRadius: 24, offset: const Offset(0, 8))],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Container(width: 34, height: 34, decoration: BoxDecoration(color: primary.withValues(alpha: 0.13), shape: BoxShape.circle), child: Icon(Icons.work_outline_rounded, color: primary, size: 17)),
                      const SizedBox(width: 9),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Rol en la oficina', style: TextStyle(color: textColor, fontSize: 14, fontWeight: FontWeight.w700)),
                        Text('Cargo y equipo asignado', style: TextStyle(color: muted, fontSize: 10)),
                      ])),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                        padding: EdgeInsets.zero,
                        onPressed: isSaving ? null : () => _closeProfileInputDialog(ctx),
                        icon: Icon(Icons.close_rounded, size: 17, color: muted),
                        style: IconButton.styleFrom(backgroundColor: surface, shape: const CircleBorder()),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    Text('Cargo o puesto', style: TextStyle(color: textColor, fontSize: 10.5, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    TextField(
                      controller: controller,
                      autofocus: false,
                      textCapitalization: TextCapitalization.words,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Ej. Diseñadora de Producto',
                        hintStyle: TextStyle(color: muted, fontSize: 10.5),
                        filled: true,
                        fillColor: surface,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: border)),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: primary, width: 1.2)),
                      ),
                      style: TextStyle(color: textColor, fontSize: 11),
                    ),
                    const SizedBox(height: 9),
                    Text('Área o departamento', style: TextStyle(color: textColor, fontSize: 10.5, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    DropdownButtonFormField<String>(
                      value: selectedArea,
                      isExpanded: true,
                      icon: Icon(Icons.keyboard_arrow_down_rounded, color: muted, size: 17),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: surface,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 0),
                        constraints: const BoxConstraints(minHeight: 38, maxHeight: 40),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: border)),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: primary, width: 1.2)),
                      ),
                      style: TextStyle(color: textColor, fontSize: 10.5),
                      hint: Text('Selecciona un área', style: TextStyle(color: muted, fontSize: 10.5)),
                      items: areas.map((area) => DropdownMenuItem(value: area, child: Text(area, maxLines: 1, overflow: TextOverflow.ellipsis))).toList(),
                      onChanged: isSaving ? null : (value) => setDialogState(() => selectedArea = value),
                    ),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(child: TextButton(onPressed: isSaving ? null : () => _closeProfileInputDialog(ctx), style: TextButton.styleFrom(backgroundColor: surface, foregroundColor: textColor, minimumSize: const Size.fromHeight(34), padding: EdgeInsets.zero), child: const Text('Cancelar', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600)))),
                      const SizedBox(width: 8),
                      Expanded(child: ElevatedButton(onPressed: isSaving || !isValid ? null : saveOfficeRole, style: ElevatedButton.styleFrom(backgroundColor: primary, foregroundColor: Colors.white, disabledBackgroundColor: primary.withValues(alpha: 0.4), minimumSize: const Size.fromHeight(34), padding: EdgeInsets.zero), child: isSaving ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Guardar', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700)))),
                    ]),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    controller.dispose();
  }

  Future<void> _showEditOfficeDialogLegacy(UserModel user) async {
    final controller = TextEditingController(text: user.office);
    bool isSaving = false;
    final primary = ThemeService.primaryColor(context);

    final suggestions = [
      'Ingeniero de Sistemas',
      'Administrador de Sistemas',
      'Director / Jefatura',
      'Especialista / Investigador',
      'Asistente Administrativo',
    ];

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final dialogBg = isDark ? const Color(0xFF0F172A) : Colors.white;
          final surfaceBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);
          final borderCol = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
          final textMuted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 440),
              decoration: BoxDecoration(
                color: dialogBg,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: borderCol, width: 1.2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.6 : 0.15),
                    blurRadius: 32,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: isDark ? 0.12 : 0.08),
                        border: Border(bottom: BorderSide(color: borderCol, width: 0.8)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981).withValues(alpha: isDark ? 0.25 : 0.15),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.35)),
                            ),
                            child: const Icon(Icons.business_rounded, color: Color(0xFF10B981), size: 22),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Oficina / Cargo',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Actualiza tu cargo o puesto institucional',
                                  style: TextStyle(fontSize: 11.5, color: textMuted),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: Icon(Icons.close_rounded, size: 20, color: textMuted),
                            splashRadius: 18,
                            onPressed: () => Navigator.of(ctx).pop(),
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Cargo o Puesto *',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: controller,
                              autofocus: true,
                              decoration: InputDecoration(
                                hintText: 'Ej. Ingeniero de Sistemas / Administrador',
                                hintStyle: TextStyle(fontSize: 12.5, color: isDark ? Colors.grey[500] : Colors.grey[400]),
                                prefixIcon: const Icon(Icons.business_rounded, size: 20),
                                filled: true,
                                fillColor: surfaceBg,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: borderCol),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: borderCol),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: primary, width: 1.5),
                                ),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Sugerencias rápidas:',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: textMuted),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: suggestions.map((sug) {
                                return InkWell(
                                  onTap: () {
                                    setDialogState(() => controller.text = sug);
                                  },
                                  borderRadius: BorderRadius.circular(8),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: controller.text.trim() == sug
                                          ? const Color(0xFF10B981).withValues(alpha: 0.18)
                                          : surfaceBg,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: controller.text.trim() == sug ? const Color(0xFF10B981) : borderCol,
                                      ),
                                    ),
                                    child: Text(
                                      sug,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: controller.text.trim() == sug ? FontWeight.bold : FontWeight.normal,
                                        color: controller.text.trim() == sug ? const Color(0xFF10B981) : textMuted,
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
                      decoration: BoxDecoration(
                        color: surfaceBg,
                        border: Border(top: BorderSide(color: borderCol, width: 0.8)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
                              style: OutlinedButton.styleFrom(
                                side: BorderSide(color: borderCol),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                padding: const EdgeInsets.symmetric(vertical: 12),
                              ),
                              child: Text(
                                'Cancelar',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: isDark ? Colors.grey[300] : Colors.grey[700],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: primary,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                elevation: 0,
                              ),
                              icon: isSaving
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                    )
                                  : const Icon(Icons.check_rounded, size: 18),
                              label: const Text('Guardar Cargo', style: TextStyle(fontWeight: FontWeight.bold)),
                              onPressed: isSaving
                                  ? null
                                  : () async {
                                      setDialogState(() => isSaving = true);
                                      final success = await _updateProfileField(
                                        user: user,
                                        position: controller.text.trim(),
                                        fieldName: 'Oficina / Cargo',
                                      );
                                      if (success && ctx.mounted) {
                                        Navigator.of(ctx).pop();
                                      } else {
                                        setDialogState(() => isSaving = false);
                                      }
                                    },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showEditAreaDialog(UserModel user) async {
    final prefs = await SharedPreferences.getInstance();
    final modalityKey = 'office_modality_${user.id}';
    final locationKey = 'office_location_${user.id}';
    String selectedModality = prefs.getString(modalityKey) ?? _selectedOfficeModality;
    if (selectedModality.isEmpty) selectedModality = 'H\u00edbrido';
    String? selectedOffice = prefs.getString(locationKey) ?? _selectedOfficeLocation;
    var isSaving = false;
    final primary = ThemeService.primaryColor(context);
    final offices = <String>{
      selectedOffice!,
      'Oficina Central - Piso 4',
      'Oficina Central - Piso 2',
      'Sede Principal',
    }.toList();

    await showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final text = isDark ? Colors.white : const Color(0xFF102027);
          final muted = isDark ? const Color(0xFF9BAAB5) : const Color(0xFF52636B);
          final fill = isDark ? const Color(0xFF172127) : const Color(0xFFF1F4F4);
          final border = isDark ? const Color(0xFF33464D) : const Color(0xFFCED8DA);
          const modalities = ['H\u00edbrido', 'Presencial', 'Remoto'];
          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 390),
              padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF101A1D) : Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: border),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Container(width: 30, height: 30, decoration: BoxDecoration(color: primary.withValues(alpha: .12), shape: BoxShape.circle), child: Icon(Icons.apartment_rounded, color: primary, size: 16)),
                  const SizedBox(width: 8),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Seleccionar oficina', style: TextStyle(color: text, fontSize: 13, fontWeight: FontWeight.w700)),
                    Text('Sede y modalidad de trabajo', style: TextStyle(color: muted, fontSize: 9)),
                  ])),
                  IconButton(visualDensity: VisualDensity.compact, constraints: const BoxConstraints.tightFor(width: 30, height: 30), padding: EdgeInsets.zero, onPressed: isSaving ? null : () => _closeProfileInputDialog(ctx), icon: Icon(Icons.close_rounded, size: 16, color: muted), style: IconButton.styleFrom(backgroundColor: fill, shape: const CircleBorder())),
                ]),
                const SizedBox(height: 10),
                Text('Sede principal', style: TextStyle(color: text, fontSize: 9.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                DropdownButtonFormField<String>(
                  value: selectedOffice,
                  isExpanded: true,
                  icon: Icon(Icons.keyboard_arrow_down_rounded, color: muted, size: 16),
                  decoration: InputDecoration(filled: true, fillColor: fill, isDense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0), constraints: const BoxConstraints(minHeight: 35, maxHeight: 38), enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: border)), focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: primary))),
                  style: TextStyle(color: text, fontSize: 9.5),
                  items: offices.map((office) => DropdownMenuItem(value: office, child: Text(office, maxLines: 1, overflow: TextOverflow.ellipsis))).toList(),
                  onChanged: isSaving ? null : (value) => setDialogState(() => selectedOffice = value),
                ),
                const SizedBox(height: 9),
                Text('Modalidad', style: TextStyle(color: text, fontSize: 9.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Row(children: modalities.map((option) {
                  final selected = selectedModality == option;
                  return Expanded(child: Padding(padding: EdgeInsets.only(right: option == modalities.last ? 0 : 5), child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: isSaving ? null : () => setDialogState(() => selectedModality = option),
                    child: Container(height: 25, alignment: Alignment.center, decoration: BoxDecoration(color: selected ? primary : fill, borderRadius: BorderRadius.circular(20)), child: Text(option, style: TextStyle(color: selected ? Colors.white : text, fontSize: 8.5, fontWeight: selected ? FontWeight.w600 : FontWeight.w400))),
                  )));
                }).toList()),
                const SizedBox(height: 11),
                Row(children: [
                  Expanded(child: TextButton(onPressed: isSaving ? null : () => _closeProfileInputDialog(ctx), style: TextButton.styleFrom(backgroundColor: fill, foregroundColor: text, minimumSize: const Size.fromHeight(33), padding: EdgeInsets.zero), child: const Text('Cancelar', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w600)))),
                  const SizedBox(width: 8),
                  Expanded(child: ElevatedButton(
                    onPressed: isSaving || selectedOffice == null ? null : () async {
                      setDialogState(() => isSaving = true);
                      await prefs.setString(locationKey, selectedOffice!);
                      await prefs.setString(modalityKey, selectedModality);
                      if (mounted) setState(() {
                        _selectedOfficeLocation = selectedOffice!;
                        _selectedOfficeModality = selectedModality;
                      });
                      if (ctx.mounted) _closeProfileInputDialog(ctx);
                    },
                    style: ElevatedButton.styleFrom(backgroundColor: primary, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(33), padding: EdgeInsets.zero),
                    child: isSaving ? const SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Guardar', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700)),
                  )),
                ]),
              ]),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showEditAreaDialogLegacy(UserModel user) async {
    final controller = TextEditingController(text: user.area);
    bool isSaving = false;
    final primary = ThemeService.primaryColor(context);

    final suggestions = [
      'Dirección General',
      'Tecnologías de la Información (OTI)',
      'Recursos Humanos',
      'Administración y Finanzas',
      'Investigación y Desarrollo',
    ];

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final dialogBg = isDark ? const Color(0xFF0F172A) : Colors.white;
          final surfaceBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);
          final borderCol = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
          final textMuted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 440),
              decoration: BoxDecoration(
                color: dialogBg,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: borderCol, width: 1.2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.6 : 0.15),
                    blurRadius: 32,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF3B82F6).withValues(alpha: isDark ? 0.12 : 0.08),
                        border: Border(bottom: BorderSide(color: borderCol, width: 0.8)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: const Color(0xFF3B82F6).withValues(alpha: isDark ? 0.25 : 0.15),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFF3B82F6).withValues(alpha: 0.35)),
                            ),
                            child: const Icon(Icons.hub_rounded, color: Color(0xFF3B82F6), size: 22),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Área Asignada',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Dirección o departamento institucional',
                                  style: TextStyle(fontSize: 11.5, color: textMuted),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: Icon(Icons.close_rounded, size: 20, color: textMuted),
                            splashRadius: 18,
                            onPressed: () => Navigator.of(ctx).pop(),
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Área o Departamento *',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: controller,
                              autofocus: true,
                              decoration: InputDecoration(
                                hintText: 'Ej. Dirección General / Tecnologías',
                                hintStyle: TextStyle(fontSize: 12.5, color: isDark ? Colors.grey[500] : Colors.grey[400]),
                                prefixIcon: const Icon(Icons.hub_rounded, size: 20),
                                filled: true,
                                fillColor: surfaceBg,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: borderCol),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: borderCol),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: primary, width: 1.5),
                                ),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Áreas institucionales frecuentes:',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: textMuted),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: suggestions.map((sug) {
                                return InkWell(
                                  onTap: () {
                                    setDialogState(() => controller.text = sug);
                                  },
                                  borderRadius: BorderRadius.circular(8),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: controller.text.trim() == sug
                                          ? const Color(0xFF3B82F6).withValues(alpha: 0.18)
                                          : surfaceBg,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: controller.text.trim() == sug ? const Color(0xFF3B82F6) : borderCol,
                                      ),
                                    ),
                                    child: Text(
                                      sug,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: controller.text.trim() == sug ? FontWeight.bold : FontWeight.normal,
                                        color: controller.text.trim() == sug ? const Color(0xFF3B82F6) : textMuted,
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
                      decoration: BoxDecoration(
                        color: surfaceBg,
                        border: Border(top: BorderSide(color: borderCol, width: 0.8)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
                              style: OutlinedButton.styleFrom(
                                side: BorderSide(color: borderCol),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                padding: const EdgeInsets.symmetric(vertical: 12),
                              ),
                              child: Text(
                                'Cancelar',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: isDark ? Colors.grey[300] : Colors.grey[700],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: primary,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                elevation: 0,
                              ),
                              icon: isSaving
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                    )
                                  : const Icon(Icons.check_rounded, size: 18),
                              label: const Text('Guardar Área', style: TextStyle(fontWeight: FontWeight.bold)),
                              onPressed: isSaving
                                  ? null
                                  : () async {
                                      setDialogState(() => isSaving = true);
                                      final success = await _updateProfileField(
                                        user: user,
                                        department: controller.text.trim(),
                                        fieldName: 'Área Asignada',
                                      );
                                      if (success && ctx.mounted) {
                                        Navigator.of(ctx).pop();
                                      } else {
                                        setDialogState(() => isSaving = false);
                                      }
                                    },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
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
      text: selectedDocType == 'CC' ? _formatDocumentThousands(originalDocument.replaceAll(RegExp(r'\D'), '')) : originalDocument,
    );
    var isSaving = false;
    final primary = ThemeService.primaryColor(context);

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final surface = isDark ? const Color(0xFF172127) : const Color(0xFFF1F4F4);
          final textColor = isDark ? Colors.white : const Color(0xFF102027);
          final muted = isDark ? const Color(0xFF9BAAB5) : const Color(0xFF52636B);
          final border = isDark ? const Color(0xFF33464D) : const Color(0xFFCED8DA);
          final maxDigits = selectedDocType == 'CC' ? 10 : (selectedDocType == 'DNI' ? 8 : 12);
          final rawDocument = controller.text.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase();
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
            insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 390),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF101A1D) : Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: border),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.16), blurRadius: 24, offset: const Offset(0, 8))],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Container(width: 34, height: 34, decoration: BoxDecoration(color: primary.withValues(alpha: 0.13), shape: BoxShape.circle), child: Icon(Icons.badge_outlined, color: primary, size: 18)),
                    const SizedBox(width: 9),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(user.documentNumber?.isNotEmpty == true ? 'Editar documento' : 'Agregar documento', style: TextStyle(color: textColor, fontSize: 14, fontWeight: FontWeight.w700)),
                      Text('Identificación personal', style: TextStyle(color: muted, fontSize: 10)),
                    ])),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                      padding: EdgeInsets.zero,
                      onPressed: isSaving ? null : () => _closeProfileInputDialog(ctx),
                      icon: Icon(Icons.close_rounded, size: 17, color: muted),
                      style: IconButton.styleFrom(backgroundColor: surface, shape: const CircleBorder()),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  Text('Tipo de documento', style: TextStyle(color: textColor, fontSize: 10.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  DropdownButtonFormField<String>(
                    value: selectedDocType,
                    isExpanded: true,
                    icon: Icon(Icons.keyboard_arrow_down_rounded, color: muted, size: 18),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: surface,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 0),
                      constraints: const BoxConstraints(minHeight: 36, maxHeight: 40),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: border)),
                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: primary, width: 1.2)),
                    ),
                    style: TextStyle(color: textColor, fontSize: 10.5),
                    items: const [
                      DropdownMenuItem(value: 'CC', child: Text('Cédula de ciudadanía (CC)')),
                      DropdownMenuItem(value: 'DNI', child: Text('DNI (8 dígitos)')),
                      DropdownMenuItem(value: 'CE', child: Text('Carné de extranjería (CE)')),
                      DropdownMenuItem(value: 'Pasaporte', child: Text('Pasaporte')),
                    ],
                    onChanged: isSaving ? null : (value) {
                      if (value == null) return;
                      setDialogState(() {
                        selectedDocType = value;
                        final clean = controller.text.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase();
                        controller.value = TextEditingValue(text: value == 'CC' ? _formatDocumentThousands(clean) : clean, selection: TextSelection.collapsed(offset: value == 'CC' ? _formatDocumentThousands(clean).length : clean.length));
                      });
                    },
                  ),
                  const SizedBox(height: 9),
                  Text('Número de documento', style: TextStyle(color: textColor, fontSize: 10.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  TextField(
                    controller: controller,
                    autofocus: false,
                    keyboardType: selectedDocType == 'CE' || selectedDocType == 'Pasaporte' ? TextInputType.text : TextInputType.number,
                    onChanged: (_) => setDialogState(() {}),
                    inputFormatters: selectedDocType == 'CC'
                        ? [_GroupedDigitsFormatter(maxDigits: maxDigits)]
                        : [FilteringTextInputFormatter.allow(RegExp(selectedDocType == 'DNI' ? r'\d' : r'[a-zA-Z0-9]')), LengthLimitingTextInputFormatter(maxDigits)],
                    decoration: InputDecoration(
                      hintText: selectedDocType == 'CC' ? '1.045.892.310' : 'Ingresa el número',
                      hintStyle: TextStyle(color: muted, fontSize: 10.5),
                      filled: true,
                      fillColor: surface,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                      isDense: true,
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: border)),
                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: primary, width: 1.2)),
                    ),
                    style: TextStyle(color: textColor, fontSize: 11, letterSpacing: 0.4),
                  ),
                  const SizedBox(height: 3),
                  Text('Ingresa tu número sin espacios ni guiones.', style: TextStyle(color: muted, fontSize: 9.5)),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(child: TextButton(onPressed: isSaving ? null : () => _closeProfileInputDialog(ctx), style: TextButton.styleFrom(backgroundColor: surface, foregroundColor: textColor, minimumSize: const Size.fromHeight(34), padding: EdgeInsets.zero), child: const Text('Cancelar', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600)))),
                    const SizedBox(width: 8),
                    Expanded(child: ElevatedButton(onPressed: isSaving || !isValid ? null : saveDocument, style: ElevatedButton.styleFrom(backgroundColor: primary, foregroundColor: Colors.white, disabledBackgroundColor: primary.withValues(alpha: 0.4), minimumSize: const Size.fromHeight(34), padding: EdgeInsets.zero), child: isSaving ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Guardar', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700)))),
                  ]),
                ],
              ),
            ),
          );
        },
      ),
    );
    controller.dispose();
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

  Future<void> _showEditDocumentDialogLegacy(UserModel user) async {
    final controller = TextEditingController(text: user.documentNumber ?? '');
    String selectedDocType = _detectDocumentType(user.documentNumber);
    bool isSaving = false;
    final primary = ThemeService.primaryColor(context);

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final dialogBg = isDark ? const Color(0xFF0F172A) : Colors.white;
          final surfaceBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);
          final borderCol = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
          final textMuted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

          final docTypes = [
            {'type': 'DNI', 'label': 'DNI (8 dígitos)', 'len': 8, 'numeric': true},
            {'type': 'CE', 'label': 'Carné Extr. (9 caract.)', 'len': 9, 'numeric': false},
            {'type': 'Pasaporte', 'label': 'Pasaporte (6-12)', 'len': 12, 'numeric': false},
          ];

          final currentSpec = docTypes.firstWhere((e) => e['type'] == selectedDocType, orElse: () => docTypes.first);
          final int maxLen = currentSpec['len'] as int;
          final bool isNumeric = currentSpec['numeric'] as bool;
          final text = controller.text.trim();
          final isValidLen = selectedDocType == 'DNI'
              ? text.length == 8
              : (selectedDocType == 'CE' ? text.length == 9 : (text.length >= 6 && text.length <= 12));

          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 440),
              decoration: BoxDecoration(
                color: dialogBg,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: borderCol, width: 1.2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.6 : 0.15),
                    blurRadius: 32,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.12 : 0.08),
                        border: Border(bottom: BorderSide(color: borderCol, width: 0.8)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.25 : 0.15),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.35)),
                            ),
                            child: const Icon(Icons.fingerprint_rounded, color: Color(0xFFF59E0B), size: 22),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Documento de Identidad',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Identificación oficial requerida para asistencias',
                                  style: TextStyle(fontSize: 11.5, color: textMuted),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: Icon(Icons.close_rounded, size: 20, color: textMuted),
                            splashRadius: 18,
                            onPressed: () => Navigator.of(ctx).pop(),
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Tipo de Documento *',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: docTypes.map((dt) {
                                final isSelected = selectedDocType == dt['type'];
                                return Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 3),
                                    child: InkWell(
                                      onTap: () {
                                        setDialogState(() {
                                          selectedDocType = dt['type'] as String;
                                        });
                                      },
                                      borderRadius: BorderRadius.circular(10),
                                      child: AnimatedContainer(
                                        duration: const Duration(milliseconds: 150),
                                        padding: const EdgeInsets.symmetric(vertical: 9),
                                        decoration: BoxDecoration(
                                          color: isSelected
                                              ? const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.25 : 0.15)
                                              : surfaceBg,
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(
                                            color: isSelected ? const Color(0xFFF59E0B) : borderCol,
                                            width: isSelected ? 1.5 : 1,
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          dt['type'] as String,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                                            color: isSelected ? const Color(0xFFF59E0B) : textMuted,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'Número de $selectedDocType *',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: controller,
                              autofocus: true,
                              keyboardType: isNumeric ? TextInputType.number : TextInputType.text,
                              maxLength: maxLen,
                              onChanged: (_) => setDialogState(() {}),
                              decoration: InputDecoration(
                                hintText: 'Ingrese número de $selectedDocType',
                                hintStyle: TextStyle(fontSize: 12.5, color: isDark ? Colors.grey[500] : Colors.grey[400]),
                                prefixIcon: const Icon(Icons.badge_outlined, size: 20),
                                suffixIcon: isValidLen
                                    ? const Icon(Icons.check_circle_rounded, color: Color(0xFF10B981), size: 20)
                                    : null,
                                counterText: '',
                                filled: true,
                                fillColor: surfaceBg,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: borderCol),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: borderCol),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: primary, width: 1.5),
                                ),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              selectedDocType == 'DNI'
                                  ? 'Debe contener 8 dígitos numéricos sin letras ni símbolos.'
                                  : (selectedDocType == 'CE'
                                      ? 'Debe contener exactamente 9 caracteres.'
                                      : 'Debe contener entre 6 y 12 caracteres oficiales.'),
                              style: TextStyle(fontSize: 11, color: textMuted),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
                      decoration: BoxDecoration(
                        color: surfaceBg,
                        border: Border(top: BorderSide(color: borderCol, width: 0.8)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
                              style: OutlinedButton.styleFrom(
                                side: BorderSide(color: borderCol),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                padding: const EdgeInsets.symmetric(vertical: 12),
                              ),
                              child: Text(
                                'Cancelar',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: isDark ? Colors.grey[300] : Colors.grey[700],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: primary,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                elevation: 0,
                              ),
                              icon: isSaving
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                    )
                                  : const Icon(Icons.check_rounded, size: 18),
                              label: const Text('Guardar Documento', style: TextStyle(fontWeight: FontWeight.bold)),
                              onPressed: isSaving
                                  ? null
                                  : () async {
                                      final rawDoc = controller.text.replaceAll(RegExp(r'''['"\s]'''), '').trim();
                                      if (selectedDocType == 'DNI' && !RegExp(r'^\d{8}$').hasMatch(rawDoc)) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                            content: const Text('El DNI debe tener exactamente 8 dígitos numéricos.'),
                                            backgroundColor: const Color(0xFFEF4444),
                                            behavior: SnackBarBehavior.floating,
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                          ),
                                        );
                                        return;
                                      } else if (selectedDocType == 'CE' && !RegExp(r'^[a-zA-Z0-9]{9}$').hasMatch(rawDoc)) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                            content: const Text('El Carné de Extranjería (CE) debe tener exactamente 9 caracteres.'),
                                            backgroundColor: const Color(0xFFEF4444),
                                            behavior: SnackBarBehavior.floating,
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                          ),
                                        );
                                        return;
                                      } else if (selectedDocType == 'Pasaporte' && (rawDoc.length < 6 || rawDoc.length > 12)) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                            content: const Text('El Pasaporte debe tener entre 6 y 12 caracteres.'),
                                            backgroundColor: const Color(0xFFEF4444),
                                            behavior: SnackBarBehavior.floating,
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                          ),
                                        );
                                        return;
                                      }

                                      setDialogState(() => isSaving = true);
                                      final success = await _updateProfileField(
                                        user: user,
                                        documentNumber: rawDoc,
                                        fieldName: 'Documento de Identidad',
                                      );
                                      if (success && ctx.mounted) {
                                        Navigator.of(ctx).pop();
                                      } else {
                                        setDialogState(() => isSaving = false);
                                      }
                                    },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showEditPhoneDialog(UserModel user) async {
    const prefixes = ['+57', '+51', '+1', '+34', '+52'];
    final storedPhone = user.phoneNumber ?? '';
    final prefixMatch = RegExp(r'^\s*(\+\d{1,4})\s*(.*)$').firstMatch(storedPhone);
    var selectedPrefix = prefixes.contains(prefixMatch?.group(1)) ? prefixMatch!.group(1)! : '+57';
    final initialDigits = (prefixMatch?.group(2) ?? storedPhone).replaceAll(RegExp(r'\D'), '');
    final controller = TextEditingController(text: _formatPhoneNumber(initialDigits));
    var isSaving = false;
    final primary = ThemeService.primaryColor(context);

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final textColor = isDark ? Colors.white : const Color(0xFF102027);
          final muted = isDark ? const Color(0xFF9BAAB5) : const Color(0xFF52636B);
          final surface = isDark ? const Color(0xFF172127) : const Color(0xFFF1F4F4);
          final border = isDark ? const Color(0xFF33464D) : const Color(0xFFCED8DA);
          final digits = controller.text.replaceAll(RegExp(r'\D'), '');
          final isValid = digits.length >= 7 && digits.length <= 15;

          Future<void> savePhone() async {
            if (!isValid || isSaving) return;
            setDialogState(() => isSaving = true);
            final success = await _updateProfileField(
              user: user,
              phoneNumber: '$selectedPrefix $digits',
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
            insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: SingleChildScrollView(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 390),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF101A1D) : Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: border),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.16), blurRadius: 24, offset: const Offset(0, 8))],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Container(width: 34, height: 34, decoration: BoxDecoration(color: primary.withValues(alpha: 0.13), shape: BoxShape.circle), child: Icon(Icons.call_outlined, color: primary, size: 17)),
                      const SizedBox(width: 9),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(user.phoneNumber?.isNotEmpty == true ? 'Editar teléfono' : 'Agregar teléfono', style: TextStyle(color: textColor, fontSize: 14, fontWeight: FontWeight.w700)),
                        Text('Número de contacto móvil', style: TextStyle(color: muted, fontSize: 10)),
                      ])),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                        padding: EdgeInsets.zero,
                        onPressed: isSaving ? null : () => _closeProfileInputDialog(ctx),
                        icon: Icon(Icons.close_rounded, size: 17, color: muted),
                        style: IconButton.styleFrom(backgroundColor: surface, shape: const CircleBorder()),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      SizedBox(
                        width: 84,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('País', style: TextStyle(color: textColor, fontSize: 10.5, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 4),
                          DropdownButtonFormField<String>(
                            value: selectedPrefix,
                            isExpanded: true,
                            icon: Icon(Icons.keyboard_arrow_down_rounded, color: muted, size: 16),
                            decoration: InputDecoration(
                              filled: true,
                              fillColor: surface,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
                              constraints: const BoxConstraints(minHeight: 36, maxHeight: 38),
                              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: border)),
                              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: primary, width: 1.2)),
                            ),
                            style: TextStyle(color: textColor, fontSize: 10.5),
                            items: prefixes.map((prefix) => DropdownMenuItem(value: prefix, child: Text(prefix))).toList(),
                            onChanged: isSaving ? null : (value) { if (value != null) setDialogState(() => selectedPrefix = value); },
                          ),
                        ]),
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Número de teléfono', style: TextStyle(color: textColor, fontSize: 10.5, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        TextField(
                          controller: controller,
                          autofocus: false,
                          keyboardType: TextInputType.phone,
                          onChanged: (_) => setDialogState(() {}),
                          inputFormatters: [const _PhoneNumberFormatter(maxDigits: 15)],
                          decoration: InputDecoration(
                            hintText: '312 458 9021',
                            hintStyle: TextStyle(color: muted, fontSize: 10.5),
                            filled: true,
                            fillColor: surface,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: border)),
                            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: primary, width: 1.2)),
                          ),
                          style: TextStyle(color: textColor, fontSize: 11),
                        ),
                      ])),
                    ]),
                    const SizedBox(height: 5),
                    Text('Usaremos este número para avisos de turno y recuperación de acceso.', style: TextStyle(color: muted, fontSize: 9.5, height: 1.2)),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(child: TextButton(onPressed: isSaving ? null : () => _closeProfileInputDialog(ctx), style: TextButton.styleFrom(backgroundColor: surface, foregroundColor: textColor, minimumSize: const Size.fromHeight(34), padding: EdgeInsets.zero), child: const Text('Cancelar', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600)))),
                      const SizedBox(width: 8),
                      Expanded(child: ElevatedButton(onPressed: isSaving || !isValid ? null : savePhone, style: ElevatedButton.styleFrom(backgroundColor: primary, foregroundColor: Colors.white, disabledBackgroundColor: primary.withValues(alpha: 0.4), minimumSize: const Size.fromHeight(34), padding: EdgeInsets.zero), child: isSaving ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Guardar', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700)))),
                    ]),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    controller.dispose();
  }

  String _formatPhoneNumber(String digits) {
    final clean = digits.replaceAll(RegExp(r'\D'), '');
    if (clean.length <= 3) return clean;
    if (clean.length <= 6) return '${clean.substring(0, 3)} ${clean.substring(3)}';
    return '${clean.substring(0, 3)} ${clean.substring(3, 6)} ${clean.substring(6)}';
  }

  Future<void> _showEditPhoneDialogLegacy(UserModel user) async {
    final controller = TextEditingController(text: user.phoneNumber ?? '');
    bool isSaving = false;
    final primary = ThemeService.primaryColor(context);

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final dialogBg = isDark ? const Color(0xFF0F172A) : Colors.white;
          final surfaceBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);
          final borderCol = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
          final textMuted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 440),
              decoration: BoxDecoration(
                color: dialogBg,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: borderCol, width: 1.2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.6 : 0.15),
                    blurRadius: 32,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: isDark ? 0.12 : 0.08),
                        border: Border(bottom: BorderSide(color: borderCol, width: 0.8)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981).withValues(alpha: isDark ? 0.25 : 0.15),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.35)),
                            ),
                            child: const Icon(Icons.phone_android_rounded, color: Color(0xFF10B981), size: 22),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Teléfono de Contacto',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Número móvil para notificaciones y seguridad',
                                  style: TextStyle(fontSize: 11.5, color: textMuted),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: Icon(Icons.close_rounded, size: 20, color: textMuted),
                            splashRadius: 18,
                            onPressed: () => Navigator.of(ctx).pop(),
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Número de Celular *',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: controller,
                              autofocus: true,
                              keyboardType: TextInputType.phone,
                              decoration: InputDecoration(
                                hintText: 'Ej. 987 654 321',
                                hintStyle: TextStyle(fontSize: 12.5, color: isDark ? Colors.grey[500] : Colors.grey[400]),
                                prefixIcon: const Icon(Icons.phone_android_rounded, size: 20),
                                filled: true,
                                fillColor: surfaceBg,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: borderCol),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: borderCol),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: primary, width: 1.5),
                                ),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Ingresa un número de celular válido para recibir alertas de marcación.',
                              style: TextStyle(fontSize: 11, color: textMuted),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
                      decoration: BoxDecoration(
                        color: surfaceBg,
                        border: Border(top: BorderSide(color: borderCol, width: 0.8)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
                              style: OutlinedButton.styleFrom(
                                side: BorderSide(color: borderCol),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                padding: const EdgeInsets.symmetric(vertical: 12),
                              ),
                              child: Text(
                                'Cancelar',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: isDark ? Colors.grey[300] : Colors.grey[700],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: primary,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                elevation: 0,
                              ),
                              icon: isSaving
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                    )
                                  : const Icon(Icons.check_rounded, size: 18),
                              label: const Text('Guardar Teléfono', style: TextStyle(fontWeight: FontWeight.bold)),
                              onPressed: isSaving
                                  ? null
                                  : () async {
                                      final rawPhone = controller.text.replaceAll(RegExp(r'''['"\s]'''), '').trim();
                                      setDialogState(() => isSaving = true);
                                      final success = await _updateProfileField(
                                        user: user,
                                        phoneNumber: rawPhone,
                                        fieldName: 'Teléfono de Contacto',
                                      );
                                      if (success && ctx.mounted) {
                                        Navigator.of(ctx).pop();
                                      } else {
                                        setDialogState(() => isSaving = false);
                                      }
                                    },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _showFieldSelectorSheet(UserModel user) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgCol = isDark ? const Color(0xFF0F172A) : Colors.white;
    final borderCol = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final textMuted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.85,
          ),
          child: Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 480),
              decoration: BoxDecoration(
                color: bgCol,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border.all(color: borderCol, width: 1),
              ),
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 42,
                        height: 4.5,
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                    const Text(
                      '¿Qué dato deseas actualizar?',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Selecciona el campo que necesitas modificar',
                      style: TextStyle(fontSize: 12, color: textMuted),
                    ),
                    const SizedBox(height: 14),
                    _buildSheetOptionTile(
                      icon: Icons.business_rounded,
                      color: const Color(0xFF10B981),
                      title: 'Oficina / Cargo',
                      subtitle: user.office.isNotEmpty ? user.office : 'Sin asignar',
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _showEditOfficeDialog(user);
                      },
                    ),
                    _buildSheetOptionTile(
                      icon: Icons.hub_rounded,
                      color: const Color(0xFF3B82F6),
                      title: 'Área Asignada',
                      subtitle: user.area.isNotEmpty ? user.area : 'Sin asignar',
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _showEditAreaDialog(user);
                      },
                    ),
                    _buildSheetOptionTile(
                      icon: Icons.fingerprint_rounded,
                      color: const Color(0xFFF59E0B),
                      title: 'Documento de Identidad',
                      subtitle: user.documentNumber?.isNotEmpty == true ? user.documentNumber! : 'No registrado',
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _showEditDocumentDialog(user);
                      },
                    ),
                    _buildSheetOptionTile(
                      icon: Icons.phone_android_rounded,
                      color: const Color(0xFF10B981),
                      title: 'Teléfono de Contacto',
                      subtitle: user.phoneNumber?.isNotEmpty == true ? user.phoneNumber! : 'No registrado',
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _showEditPhoneDialog(user);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSheetOptionTile({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final itemBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);
    final borderCol = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: itemBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderCol, width: 1),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: isDark ? 0.2 : 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: color.withValues(alpha: 0.25)),
                  ),
                  child: Icon(icon, size: 20, color: color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          color: isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
                ),
              ],
            ),
          ),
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
        await StorageService.updateCurrentUser(currentUser.copyWith(photoUrl: base64Image));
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
        final newRemoteUrl = await UsersService.uploadPhotoBase64(base64Image, updateStorage: false);
        if (newRemoteUrl.isNotEmpty && mounted) {
          // Pre-calentar la imagen remota en memoria para que no haya parpadeo negro ni descarga pendiente
          try {
            final provider = appCachedImageProvider(newRemoteUrl);
            if (provider != null) {
              await precacheImage(provider, context);
            }
          } catch (_) {}
          final userNow = StorageService.currentUser;
          if (userNow != null) {
            await StorageService.updateCurrentUser(userNow.copyWith(photoUrl: newRemoteUrl));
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
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border.all(
                  color: ThemeService.cardBorder(ctx),
                  width: 1,
                ),
              ),
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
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
                          color: isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                      subtitle: Text(
                        'Usa la cámara de tu teléfono móvil',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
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
                          color: isDark ? Colors.white : const Color(0xFF0F172A),
                        ),
                      ),
                      subtitle: Text(
                        'Selecciona una imagen de tu galería',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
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
  Future<void> _showChangePasswordDialog(UserModel user, [BuildContext? sourceContext]) async {
    final dialogContext = sourceContext ?? context;
    final codeController = TextEditingController();
    final newPwController = TextEditingController();
    final confirmPwController = TextEditingController();

    int step = 1; // 1: Solicitar código al correo, 2: Ingresar código y nueva contraseña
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
            insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            titlePadding: const EdgeInsets.fromLTRB(16, 14, 10, 4),
            contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            actionsPadding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
            actionsAlignment: MainAxisAlignment.spaceBetween,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            backgroundColor: ThemeService.cardBg(context),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: (step == 1 ? primaryColor : Colors.green).withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    step == 1 ? Icons.mark_email_read_outlined : Icons.lock_reset_rounded,
                    color: step == 1 ? primaryColor : Colors.green,
                    size: 19,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    step == 1 ? 'Cambiar contrase\u00f1a' : 'Verificar y cambiar',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints.tightFor(width: 34, height: 34),
                  padding: EdgeInsets.zero,
                  onPressed: isSubmitting ? null : () => Navigator.of(ctx).pop(),
                  icon: Icon(Icons.close_rounded, size: 18, color: isDark ? const Color(0xFFB3C0C8) : const Color(0xFF52636B)),
                  style: IconButton.styleFrom(backgroundColor: isDark ? const Color(0xFF253238) : const Color(0xFFF1F3F3), shape: const CircleBorder()),
                ),
              ],
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (step == 1) ...[
                    Text('Verificaci\u00f3n por correo', style: TextStyle(fontSize: 11, color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B))),
                    const SizedBox(height: 10),

                    // Tarjeta de Correo Destino (Solo lectura)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF172127) : const Color(0xFFF1F4F4),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: primaryColor, width: .9),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.mail_outline_rounded, size: 18, color: primaryColor),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              user.email,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: isDark ? Colors.white : const Color(0xFF0F172A),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Icon(Icons.check_circle_outline_rounded, size: 17, color: primaryColor),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Center(
                      child: TextButton(
                        style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5), minimumSize: const Size(0, 30), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                        child: const Text('\u00bfYa tienes un c\u00f3digo?  Ingresa aqu\u00ed', style: TextStyle(fontSize: 11.5)),
                        onPressed: isSubmitting
                            ? null
                            : () {
                                setModalState(() {
                                  step = 2;
                                  errorMessage = null;
                                });
                              },
                      ),
                    ),
                  ] else ...[
                    Text(
                      'Ingresa el código de seguridad enviado a:\n${user.email}',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Código de Seguridad
                    const Text('Código de Verificación *', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: codeController,
                      keyboardType: TextInputType.text,
                      decoration: InputDecoration(
                        hintText: 'Ingresa el código recibido en tu correo',
                        prefixIcon: const Icon(Icons.pin_outlined, size: 20),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        icon: const Icon(Icons.replay_rounded, size: 15),
                        label: const Text('Reenviar código al correo', style: TextStyle(fontSize: 11.5)),
                        onPressed: isSubmitting
                            ? null
                            : () async {
                                setModalState(() => isSubmitting = true);
                                try {
                                  final msg = await AuthService.forgotPassword(user.email);
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(msg), backgroundColor: Colors.green),
                                    );
                                  }
                                } catch (e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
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
                    const Text('Nueva Contraseña Fuerte *', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: newPwController,
                      obscureText: obscureNew,
                      decoration: InputDecoration(
                        hintText: 'Mínimo 8 caract. con símbolos o guiones (- _)',
                        prefixIcon: const Icon(Icons.security_rounded, size: 20),
                        suffixIcon: IconButton(
                          icon: Icon(obscureNew ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 20),
                          onPressed: () => setModalState(() => obscureNew = !obscureNew),
                        ),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Confirmar Nueva Contraseña
                    const Text('Confirmar Nueva Contraseña *', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    TextField(
                      controller: confirmPwController,
                      obscureText: obscureConfirm,
                      decoration: InputDecoration(
                        hintText: 'Repite la nueva contraseña',
                        prefixIcon: const Icon(Icons.check_circle_outline_rounded, size: 20),
                        suffixIcon: IconButton(
                          icon: Icon(obscureConfirm ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 20),
                          onPressed: () => setModalState(() => obscureConfirm = !obscureConfirm),
                        ),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
                          const Icon(Icons.error_outline_rounded, color: Colors.red, size: 16),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              errorMessage!,
                              style: const TextStyle(color: Colors.red, fontSize: 12),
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
                style: TextButton.styleFrom(backgroundColor: isDark ? const Color(0xFF253238) : const Color(0xFFF1F3F3), foregroundColor: isDark ? Colors.white : const Color(0xFF102027), shape: const StadiumBorder(), padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10)),
                child: Text(step == 2 ? 'Atrás' : 'Cancelar', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryColor,
                  foregroundColor: Colors.white,
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 10),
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
                            final msg = await AuthService.forgotPassword(user.email);
                            setModalState(() {
                              step = 2;
                              isSubmitting = false;
                            });

                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Row(
                                    children: [
                                      const Icon(Icons.mark_email_read_rounded, color: Colors.white, size: 20),
                                      const SizedBox(width: 10),
                                      Expanded(child: Text(msg)),
                                    ],
                                  ),
                                  backgroundColor: ThemeService.primaryColor(context),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                          } catch (e) {
                            setModalState(() {
                              isSubmitting = false;
                              errorMessage = e.toString().replaceAll('Exception: ', '');
                            });
                          }
                        } else {
                          // PASO 2: Confirmar código y aplicar nueva contraseña usando resetPassword
                          final code = codeController.text.trim();
                          final newPw = newPwController.text.trim();
                          final confirmPw = confirmPwController.text.trim();

                          if (code.isEmpty) {
                            setModalState(() => errorMessage = 'Ingresa el código que te enviamos al correo.');
                            return;
                          }
                          if (newPw.length < 8) {
                            setModalState(() => errorMessage = 'La nueva contraseña debe tener al menos 8 caracteres.');
                            return;
                          }
                          if (!RegExp(r'[A-Z]').hasMatch(newPw)) {
                            setModalState(() => errorMessage = 'Debe incluir al menos una letra mayúscula (A-Z).');
                            return;
                          }
                          if (!RegExp(r'[a-z]').hasMatch(newPw)) {
                            setModalState(() => errorMessage = 'Debe incluir al menos una letra minúscula (a-z).');
                            return;
                          }
                          if (!RegExp(r'\d').hasMatch(newPw)) {
                            setModalState(() => errorMessage = 'Debe incluir al menos un número (0-9).');
                            return;
                          }
                          if (!RegExp(r'[!@#$%^&*(),.?":{}|<>_\-+=\[\]\\/;~`]').hasMatch(newPw)) {
                            setModalState(() => errorMessage = 'Debe incluir al menos un símbolo especial (!@#\$%- o _).');
                            return;
                          }
                          if (newPw != confirmPw) {
                            setModalState(() => errorMessage = 'Las nuevas contraseñas no coinciden.');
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
                                  SnackBar(
                                    content: Row(
                                      children: [
                                        const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                                        const SizedBox(width: 10),
                                        Expanded(child: Text('$msg Inicia sesión con tu nueva contraseña.')),
                                      ],
                                    ),
                                    backgroundColor: Colors.green,
                                    behavior: SnackBarBehavior.floating,
                                    duration: const Duration(seconds: 4),
                                  ),
                                );
                                Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
                                  MaterialPageRoute(builder: (_) => const LoginScreen()),
                                  (route) => false,
                                );
                              }
                            }
                          } catch (e) {
                            setModalState(() {
                              isSubmitting = false;
                              errorMessage = e.toString().replaceAll('Exception: ', '');
                            });
                          }
                        }
                      },
                child: isSubmitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                      )
                    : Text(step == 1 ? 'Enviar C\u00f3digo' : 'Actualizar contrase\u00f1a', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
              ),
            ],
          );
        },
      ),
    );
  }

  // --- DIÁLOGO DE CAMBIO DE CORREO ELECTRÓNICO (PASO 1: ENVIAR OTP -> PASO 2: CONFIRMAR) ---
  Future<void> _showChangeEmailDialog(UserModel user, [BuildContext? sourceContext]) async {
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
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            backgroundColor: ThemeService.cardBg(context),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: step == 1
                        ? primaryColor.withValues(alpha: 0.15)
                        : Colors.green.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    step == 1 ? Icons.mark_email_read_outlined : Icons.lock_clock_rounded,
                    color: step == 1 ? primaryColor : Colors.green,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    step == 1 ? 'Cambiar Correo' : 'Verificar Código',
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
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
                      'Solo cambiará tu correo de acceso. Se conservan todas tus asistencias y permisos.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Correo Actual (Solo lectura)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.04),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: isDark ? Colors.white12 : Colors.black12),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.email_outlined, size: 18, color: Colors.grey),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              user.email,
                              style: TextStyle(
                                fontSize: 13,
                                color: isDark ? Colors.white70 : Colors.black87,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          const Icon(Icons.lock_outline, size: 16, color: Colors.grey),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Nuevo Correo
                    TextField(
                      controller: newEmailController,
                      keyboardType: TextInputType.emailAddress,
                      decoration: InputDecoration(
                        labelText: 'Nuevo correo electrónico',
                        hintText: 'ejemplo@iiap.gob.pe',
                        prefixIcon: const Icon(Icons.alternate_email_rounded, size: 20),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                    ),
                  ] else ...[
                    Text(
                      'Ingresa el código de 6 dígitos enviado a:\n${newEmailController.text.trim().toLowerCase()}',
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 18),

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
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            contentPadding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: TextButton.icon(
                        icon: const Icon(Icons.replay_rounded, size: 16),
                        label: const Text('Reenviar código', style: TextStyle(fontSize: 12)),
                        onPressed: isSubmitting
                            ? null
                            : () async {
                                final email = newEmailController.text.trim().toLowerCase();
                                setModalState(() => isSubmitting = true);
                                try {
                                  await AuthService.requestEmailChange(email);
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Código reenviado exitosamente.'),
                                        backgroundColor: Colors.green,
                                      ),
                                    );
                                  }
                                } catch (e) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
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
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline_rounded, color: Colors.red, size: 16),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              currentError!,
                              style: const TextStyle(color: Colors.red, fontSize: 12),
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
                onPressed: isSubmitting ? null : () => Navigator.of(ctx).pop(),
                child: const Text('Cancelar'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: step == 1 ? primaryColor : Colors.green,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: isSubmitting
                    ? null
                    : () async {
                        final newEmail = newEmailController.text.trim().toLowerCase();

                        if (step == 1) {
                          // Validaciones Paso 1
                          if (newEmail.isEmpty) {
                            setModalState(() => currentError = 'Ingresa el nuevo correo electrónico.');
                            return;
                          }
                          final emailRegex = RegExp(r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$');
                          if (!emailRegex.hasMatch(newEmail)) {
                            setModalState(() => currentError = 'Ingresa un correo electrónico válido.');
                            return;
                          }
                          if (newEmail == user.email.toLowerCase()) {
                            setModalState(() => currentError = 'El nuevo correo no puede ser igual al actual.');
                            return;
                          }

                          setModalState(() {
                            isSubmitting = true;
                            currentError = null;
                          });

                          try {
                            final res = await AuthService.requestEmailChange(newEmail);
                            setModalState(() {
                              step = 2;
                              isSubmitting = false;
                            });
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(res['message']?.toString() ?? 'Código de 6 dígitos enviado a $newEmail. Revisa tu correo.'),
                                  backgroundColor: ThemeService.primaryColor(context),
                                  behavior: SnackBarBehavior.floating,
                                  duration: const Duration(seconds: 4),
                                ),
                              );
                            }
                          } catch (e) {
                            setModalState(() {
                              isSubmitting = false;
                              currentError = e.toString().replaceAll('Exception: ', '');
                            });
                          }
                        } else {
                          // Validaciones Paso 2
                          final code = otpController.text.trim();
                          if (code.length != 6) {
                            setModalState(() => currentError = 'El código debe tener exactamente 6 dígitos.');
                            return;
                          }

                          setModalState(() {
                            isSubmitting = true;
                            currentError = null;
                          });

                          try {
                            final updated = await AuthService.confirmEmailChange(
                              newEmail: newEmail,
                              code: code,
                            );

                            if (context.mounted) {
                              Navigator.of(ctx).pop();
                              setState(() {});
                              _refreshProfile();
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('¡Correo actualizado con éxito a ${updated.email}!'),
                                  backgroundColor: Colors.green,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                          } catch (e) {
                            setModalState(() {
                              isSubmitting = false;
                              currentError = e.toString().replaceAll('Exception: ', '');
                            });
                          }
                        }
                      },
                child: isSubmitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                      )
                    : Text(step == 1 ? 'Enviar Código' : 'Confirmar Cambio'),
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
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cerrar Sesión', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    // Redirección inmediata y segura al Login usando el navigatorKey global sin bloqueos
    final nav = StorageService.navigatorKey.currentState ?? Navigator.of(dialogContext, rootNavigator: true);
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

  Color _innerBoxBg(BuildContext context) {
    final hasWallpaper = WallpaperService.currentWallpaper.hasWallpaper;
    return hasWallpaper
        ? ThemeService.containerColor(context).withValues(alpha: 0.22)
        : ThemeService.containerColor(context).withValues(alpha: 0.35);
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
              backgroundColor: hasWallpaper ? Colors.transparent : ThemeService.scaffoldBg(context),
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
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: _cardBg(context),
                      border: Border(bottom: BorderSide(color: _cardBorder(context))),
                    ),
                    child: Row(children: [
                      AppCachedAvatar(imageUrl: user.photoUrl, name: user.fullName, size: 42, backgroundColor: primaryColor.withValues(alpha: 0.18), textColor: primaryColor),
                      const SizedBox(width: 9),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(user.fullName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: isDark ? Colors.white : darkSlate, fontSize: 14, fontWeight: FontWeight.w700)),
                        Text(user.position?.isNotEmpty == true ? user.position! : 'Colaborador', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B), fontSize: 11)),
                      ])),
                      ValueListenableBuilder<bool>(valueListenable: ConnectivityService.isOnlineNotifier, builder: (context, online, _) => Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(color: online ? const Color(0xFFD2F3E2) : const Color(0xFFFCE2E2), borderRadius: BorderRadius.circular(18)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.circle, size: 7, color: online ? const Color(0xFF18794E) : Colors.red), const SizedBox(width: 5), Text(online ? 'En línea' : 'Offline', style: TextStyle(color: online ? const Color(0xFF155D42) : Colors.red.shade800, fontSize: 10, fontWeight: FontWeight.w600))]),
                      )),
                    ]),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 14, bottom: 12),
                    child: Row(children: [
                      Expanded(child: Text('Perfil', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: isDark ? Colors.white : darkSlate))),
                      IconButton(
                        tooltip: 'Notificaciones y ajustes',
                        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _buildProfileSettingsScreen(user))),
                        icon: Icon(Icons.settings_outlined, color: isDark ? Colors.white : darkSlate),
                        style: IconButton.styleFrom(backgroundColor: ThemeService.containerColor(context).withValues(alpha: 0.5)),
                      ),
                    ]),
                  ),

                  // ==========================================
                  // 1. SECCIÓN SUPERIOR: AVATAR, NOMBRE Y ROL
                  // ==========================================
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
                    decoration: BoxDecoration(color: _cardBg(context), borderRadius: BorderRadius.circular(22), border: Border.all(color: _cardBorder(context), width: 1.2)),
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
                                tag: user.photoUrl != null && user.photoUrl!.isNotEmpty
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
                                      : ThemeService.primaryColor(context),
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
                                    color: ThemeService.primaryColor(context),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: _cardBg(context),
                                      width: 2.5,
                                    ),
                                  ),
                                  child: const Icon(Icons.camera_alt_rounded, size: 14, color: Colors.white),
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
                            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                          ),
                        ),
                        const SizedBox(height: 10),

                        // Badge de Rol Institucional
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                          decoration: BoxDecoration(
                            color: ThemeService.containerColor(context).withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: primaryColor.withValues(alpha: 0.35),
                              width: 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.person_outline_rounded, size: 13, color: primaryColor),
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
                  Align(alignment: Alignment.centerLeft, child: Text('Información', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: isDark ? Colors.white : darkSlate))),
                  const SizedBox(height: 8),

                  // ==========================================
                  // 2. TARJETA: INFORMACIÓN INSTITUCIONAL
                  // ==========================================
                  _buildProfileInformationCard(context, user),

                  const SizedBox(height: 18),
                  Align(alignment: Alignment.centerLeft, child: Text('Personalización', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: isDark ? Colors.white : darkSlate))),
                  const SizedBox(height: 8),

                  // ==========================================
                  // 3. TARJETA: TEMA Y APARIENCIA (ESTILO MOCKUP)
                  // ==========================================
                  _buildProfileThemeCard(context, isDark),

                  const SizedBox(height: 16),

                  // ==========================================
                  // 4. TARJETA: SEGURIDAD Y CUENTA
                  // ==========================================
                  if (false) ...[
                    _buildSecurityAndAccountCard(context, user, isDark),

                  const SizedBox(height: 22),

                  // ==========================================
                  // 5. BOTÓN CERRAR SESIÓN
                  // ==========================================
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _cardBg(context),
                        foregroundColor: const Color(0xFFEF4444),
                        elevation: 0,
                        side: BorderSide(
                          color: const Color(0xFFEF4444).withValues(alpha: 0.3),
                          width: 1,
                        ),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: _handleLogout,
                      icon: const Icon(Icons.logout_rounded, size: 18, color: Color(0xFFF87171)),
                      label: const Text(
                        'Cerrar Sesión',
                        style: TextStyle(
                          color: Color(0xFFF87171),
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 16),
                  ],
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
      onChangePassword: (settingsContext) => _showChangePasswordDialog(user, settingsContext),
      onChangeEmail: (settingsContext) => _showChangeEmailDialog(user, settingsContext),
      onLogout: (settingsContext) => _handleLogout(settingsContext),
    );
  }

  Widget _buildProfileSettingsScreenLegacy(BuildContext settingsContext, UserModel user) {
    final isDark = Theme.of(settingsContext).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : const Color(0xFF111827);
    return Scaffold(
      backgroundColor: WallpaperService.currentWallpaper.hasWallpaper ? Colors.transparent : ThemeService.scaffoldBg(settingsContext),
      appBar: AppBar(
        title: Text('Ajustes', style: TextStyle(color: textColor, fontWeight: FontWeight.w700)),
        iconTheme: IconThemeData(color: textColor),
        backgroundColor: WallpaperService.currentWallpaper.hasWallpaper ? Colors.transparent : ThemeService.scaffoldBg(settingsContext),
        elevation: 0,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Responsive.constrained(
            settingsContext,
            maxTabletWidth: 600,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildSecurityAndAccountCard(settingsContext, user, isDark),
                const SizedBox(height: 24),
                SizedBox(
                  height: 50,
                  child: OutlinedButton.icon(
                    onPressed: () => _handleLogout(settingsContext),
                    icon: const Icon(Icons.logout_rounded, color: Color(0xFFEF4444)),
                    label: const Text('Cerrar sesión', style: TextStyle(color: Color(0xFFEF4444), fontWeight: FontWeight.bold)),
                    style: OutlinedButton.styleFrom(side: const BorderSide(color: Color(0xFF7F3434)), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildProfileInformationCard(BuildContext context, UserModel user) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = ThemeService.primaryColor(context);
    final muted = isDark ? const Color(0xFFB5C0C8) : const Color(0xFF536273);
    final rows = <Widget>[
      _profileInformationRow(context, Icons.badge_outlined, 'Documento', user.documentNumber?.isNotEmpty == true ? '${_getDocumentLabel(user.documentNumber)}  ${user.documentNumber}' : 'Agregar documento', () => _showEditDocumentDialog(user), primary, muted),
      _profileInformationRow(context, Icons.call_outlined, 'Teléfono', user.phoneNumber?.isNotEmpty == true ? user.phoneNumber! : 'Agregar teléfono', () => _showEditPhoneDialog(user), primary, muted),
      _profileInformationRow(context, Icons.work_outline_rounded, 'Rol en la oficina', user.office.isNotEmpty ? user.office : 'Sin asignar', () => _showEditOfficeDialog(user), primary, muted),
      _profileInformationRow(context, Icons.apartment_rounded, 'Oficina', '$_selectedOfficeLocation · $_selectedOfficeModality', () => _showEditAreaDialog(user), primary, muted),
    ];

    return Container(
      decoration: BoxDecoration(color: _cardBg(context), border: Border.all(color: _cardBorder(context), width: 1.1), borderRadius: BorderRadius.circular(20)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(19),
        child: Column(children: [
          for (var i = 0; i < rows.length; i++) ...[
            rows[i],
            if (i < rows.length - 1) Divider(height: 1, thickness: 1, color: _cardBorder(context)),
          ],
        ]),
      ),
    );
  }

  Widget _profileInformationRow(BuildContext context, IconData icon, String label, String value, VoidCallback onTap, Color primary, Color muted) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(children: [
          Container(width: 38, height: 38, decoration: BoxDecoration(color: ThemeService.containerColor(context).withValues(alpha: 0.48), shape: BoxShape.circle), child: Icon(icon, size: 18, color: primary)),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(fontSize: 11, color: muted)),
            const SizedBox(height: 3),
            Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: isDark ? Colors.white : const Color(0xFF111827))),
          ])),
        ]),
      ),
    );
  }

  Widget _buildProfileThemeCard(BuildContext context, bool isDark) {
    final textColor = isDark ? Colors.white : const Color(0xFF111827);
    final mutedColor = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final primary = ThemeService.primaryColor(context);
    return AnimatedBuilder(
      animation: Listenable.merge([ThemeService.themeModeNotifier, ThemeService.accentColorNotifier]),
      builder: (context, _) {
        final selected = ThemeService.currentAccent;
        return Container(
          decoration: BoxDecoration(color: _cardBg(context), border: Border.all(color: _cardBorder(context), width: 1.1), borderRadius: BorderRadius.circular(20)),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(children: [
                Icon(Icons.palette_outlined, color: primary, size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text('Tema de la app', style: TextStyle(color: textColor, fontSize: 14, fontWeight: FontWeight.w700))),
                Text(selected.displayName.toLowerCase().split(' ').map((w) => '${w[0].toUpperCase()}${w.substring(1)}').join(' '), style: TextStyle(color: mutedColor, fontSize: 11)),
              ]),
            ),
            SizedBox(
              height: 52,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                itemCount: AppAccentColor.values.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final item = AppAccentColor.values[index];
                  final chosen = item == selected;
                  return InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => ThemeService.setAccentColor(item),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: chosen ? primary : Colors.transparent, width: 2)),
                      child: Center(
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(color: item.accentSample, shape: BoxShape.circle),
                          child: chosen ? Icon(Icons.check_rounded, size: 18, color: item.accentSample.computeLuminance() > 0.48 ? const Color(0xFF102027) : Colors.white) : null,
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
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WallpaperScreen())),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Row(children: [
                    Container(width: 40, height: 40, decoration: BoxDecoration(color: ThemeService.containerColor(context).withValues(alpha: 0.48), shape: BoxShape.circle), child: Icon(Icons.wallpaper_outlined, color: primary, size: 18)),
                    const SizedBox(width: 14),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Fondo de pantalla', style: TextStyle(color: textColor, fontSize: 14, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(wallpaper.hasWallpaper ? wallpaper.title : 'Predeterminado', style: TextStyle(color: mutedColor, fontSize: 11)),
                    ])),
                    TextButton.icon(
                      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const WallpaperScreen())),
                      icon: Icon(Icons.add_photo_alternate_outlined, size: 15, color: primary),
                      label: Text(wallpaper.hasWallpaper ? 'Cambiar' : 'Agregar', style: TextStyle(color: primary, fontSize: 11, fontWeight: FontWeight.w600)),
                      style: TextButton.styleFrom(backgroundColor: ThemeService.containerColor(context).withValues(alpha: 0.35), padding: const EdgeInsets.symmetric(horizontal: 11)),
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

  Widget _buildThemeAndAppearanceCard(BuildContext context, bool isDark) {
    const mintGreen = Color(0xFF34D399);

    return AnimatedBuilder(
      animation: Listenable.merge([
        ThemeService.themeModeNotifier,
        ThemeService.accentColorNotifier,
      ]),
      builder: (context, _) {
        final currentAccent = ThemeService.currentAccent;

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _cardBg(context),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: _cardBorder(context),
              width: 1.2,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header: Icono + Título + Badge de Tema
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: const [
                      Icon(Icons.public_rounded, color: mintGreen, size: 18),
                      SizedBox(width: 8),
                      Text(
                        'Tema y Apariencia',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFF064E3B).withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.35)),
                    ),
                    child: Text(
                      currentAccent.displayName.toUpperCase(),
                      style: const TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                        color: mintGreen,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Carrusel horizontal de temas estilo ventana/mockup
              SizedBox(
                height: 94,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  itemCount: AppAccentColor.values.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (context, index) {
                    final item = AppAccentColor.values[index];
                    final isSelected = item == currentAccent;
                    final itemColor = item.accentSample;

                    return GestureDetector(
                      onTap: () {
                        if (item != currentAccent) {
                          ThemeService.setAccentColor(item);
                        }
                      },
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 88,
                            height: 64,
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: _innerBoxBg(context),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isSelected
                                    ? itemColor
                                    : (isDark ? const Color(0xFF1E2C38) : const Color(0xFFCBD5E1)),
                                width: isSelected ? 1.8 : 1,
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Container(
                                      width: 9,
                                      height: 9,
                                      decoration: BoxDecoration(
                                        color: itemColor,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    if (isSelected)
                                      Icon(Icons.check_circle_rounded, size: 13, color: itemColor),
                                  ],
                                ),
                                Container(
                                  height: 3,
                                  width: double.infinity,
                                  decoration: BoxDecoration(
                                    color: itemColor,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            item.displayName,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                              color: isSelected
                                  ? (isDark ? Colors.white : const Color(0xFF0F172A))
                                  : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B)),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),

              const SizedBox(height: 12),

              // Tile de Fondo de Pantalla
              ValueListenableBuilder<WallpaperItem>(
                valueListenable: WallpaperService.wallpaperNotifier,
                builder: (context, wallpaper, _) {
                  return InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const WallpaperScreen()),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: _innerBoxBg(context),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: _cardBorder(context).withValues(alpha: 0.6),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: mintGreen.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.wallpaper_rounded, color: mintGreen, size: 18),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text(
                                  'Fondo de Pantalla',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  wallpaper.hasWallpaper ? 'Activo: ${wallpaper.title}' : 'Color sólido predeterminado',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: const [
                              Text(
                                'Cambiar',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: mintGreen,
                                ),
                              ),
                              SizedBox(width: 3),
                              Icon(Icons.chevron_right_rounded, size: 16, color: mintGreen),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  /// Tarjeta de Seguridad y Cuenta (Cambiar Contraseña, Correo, Notificaciones)
  Widget _buildSecurityAndAccountCard(BuildContext context, UserModel user, bool isDark) {
    const mintGreen = Color(0xFF34D399);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _cardBg(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: _cardBorder(context),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: const [
              Icon(Icons.shield_outlined, color: mintGreen, size: 18),
              SizedBox(width: 8),
              Text(
                'Seguridad y Cuenta',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // 1. Cambiar Contraseña
          _buildSecurityTile(
            context: context,
            icon: Icons.history_rounded,
            title: 'Cambiar Contraseña',
            subtitle: 'Actualiza tu clave de acceso institucional',
            onTap: () => _showChangePasswordDialog(user, context),
          ),
          const SizedBox(height: 10),

          // 2. Cambiar Correo Electrónico
          _buildSecurityTile(
            context: context,
            icon: Icons.mail_outline_rounded,
            title: 'Cambiar Correo Electrónico',
            subtitle: 'Correo para confirmaciones y alertas',
            onTap: () => _showChangeEmailDialog(user, context),
          ),
          const SizedBox(height: 10),

          // 3. Configuración de Notificaciones
          _buildSecurityTile(
            context: context,
            icon: Icons.notifications_active_outlined,
            title: 'Configuración de Notificaciones',
            subtitle: 'Alarmas de entrada, refrigerio y salida',
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const NotificationsSettingsScreen()),
              );
            },
          ),
        ],
      ),
    );
  }

  /// Tile interactivo para la sección de Seguridad
  Widget _buildSecurityTile({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool isDanger = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const mintGreen = Color(0xFF34D399);
    final accentColor = isDanger ? const Color(0xFFEF4444) : mintGreen;

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: _innerBoxBg(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: _cardBorder(context).withValues(alpha: 0.6),
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: accentColor, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: isDanger
                          ? const Color(0xFFEF4444)
                          : (isDark ? Colors.white : const Color(0xFF0F172A)),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
            ),
          ],
        ),
      ),
    );
  }

  /// Tarjeta de Información Institucional con estilo de tarjetas individuales
  Widget _buildInstitutionalInfoCard(BuildContext context, UserModel user) {
    const mintGreen = Color(0xFF34D399);

    final docLabel = _getDocumentLabel(user.documentNumber);
    final hasDoc = user.documentNumber?.isNotEmpty == true;
    final hasPhone = user.phoneNumber?.isNotEmpty == true;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _cardBg(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: _cardBorder(context),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Icono + Título + Botón Editar
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: const [
                  Icon(Icons.badge_rounded, color: mintGreen, size: 18),
                  SizedBox(width: 8),
                  Text(
                    'Información Institucional',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
              InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => _showFieldSelectorSheet(user),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF064E3B).withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.35)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: const [
                      Icon(Icons.edit_rounded, size: 12, color: mintGreen),
                      SizedBox(width: 4),
                      Text(
                        'Editar',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          color: mintGreen,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // 1. OFICINA / CARGO
          _buildInstitutionalTile(
            context: context,
            icon: Icons.business_rounded,
            label: 'OFICINA / CARGO',
            value: user.office.isNotEmpty ? user.office : 'Sin asignar',
            isPlaceholder: user.office.isEmpty,
            onTap: () => _showEditOfficeDialog(user),
          ),
          const SizedBox(height: 10),

          // 2. ÁREA ASIGNADA
          _buildInstitutionalTile(
            context: context,
            icon: Icons.hub_rounded,
            label: 'ÁREA ASIGNADA',
            value: user.area.isNotEmpty ? user.area : 'Sin asignar',
            isPlaceholder: user.area.isEmpty,
            onTap: () => _showEditAreaDialog(user),
          ),
          const SizedBox(height: 10),

          // 3. DOCUMENTO DE IDENTIDAD
          _buildInstitutionalTile(
            context: context,
            icon: Icons.fingerprint_rounded,
            label: 'DOCUMENTO DE IDENTIDAD ($docLabel)',
            value: hasDoc ? user.documentNumber! : 'No registrado',
            isPlaceholder: !hasDoc,
            trailingAction: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: hasDoc
                    ? const Color(0xFF10B981).withValues(alpha: 0.15)
                    : const Color(0xFFD97706).withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: hasDoc ? const Color(0xFF10B981) : const Color(0xFFD97706),
                  width: 1,
                ),
              ),
              child: Text(
                hasDoc ? 'Registrado' : 'Completar',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: hasDoc ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                ),
              ),
            ),
            onTap: () => _showEditDocumentDialog(user),
          ),
          const SizedBox(height: 10),

          // 4. TELÉFONO DE CONTACTO
          _buildInstitutionalTile(
            context: context,
            icon: Icons.phone_android_rounded,
            label: 'TELÉFONO DE CONTACTO',
            value: hasPhone ? user.phoneNumber! : 'No registrado',
            isPlaceholder: !hasPhone,
            trailingAction: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: hasPhone
                    ? const Color(0xFF10B981).withValues(alpha: 0.15)
                    : const Color(0xFFD97706).withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: hasPhone ? const Color(0xFF10B981) : const Color(0xFFD97706),
                  width: 1,
                ),
              ),
              child: Text(
                hasPhone ? 'Verificado' : 'Completar',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: hasPhone ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                ),
              ),
            ),
            onTap: () => _showEditPhoneDialog(user),
          ),
        ],
      ),
    );
  }

  /// Tile individual para información institucional
  Widget _buildInstitutionalTile({
    required BuildContext context,
    required IconData icon,
    required String label,
    required String value,
    bool isPlaceholder = false,
    Widget? trailingAction,
    VoidCallback? onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const mintGreen = Color(0xFF34D399);

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: _innerBoxBg(context),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: _cardBorder(context).withValues(alpha: 0.6),
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: mintGreen.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: mintGreen, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.8,
                      color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: isPlaceholder ? FontWeight.w500 : FontWeight.bold,
                      fontStyle: isPlaceholder ? FontStyle.italic : FontStyle.normal,
                      color: isPlaceholder
                          ? const Color(0xFFF59E0B)
                          : (isDark ? Colors.white : const Color(0xFF0F172A)),
                    ),
                  ),
                ],
              ),
            ),
            if (trailingAction != null) ...[
              const SizedBox(width: 8),
              trailingAction,
            ],
          ],
        ),
      ),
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
  bool _notificationsEnabled = true;

  @override
  void initState() {
    super.initState();
    NotificationService.isMutedNotifier.addListener(_syncNotificationSwitch);
    _notificationsEnabled = !NotificationService.isMutedNotifier.value;
    SharedPreferences.getInstance().then((prefs) {
      if (mounted) setState(() => _notificationsEnabled = !(prefs.getBool('notifications_muted_v1') ?? false));
    });
  }

  @override
  void dispose() {
    NotificationService.isMutedNotifier.removeListener(_syncNotificationSwitch);
    super.dispose();
  }

  void _syncNotificationSwitch() {
    if (mounted) setState(() => _notificationsEnabled = !NotificationService.isMutedNotifier.value);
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

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : const Color(0xFF111827);
    final hasWallpaper = WallpaperService.currentWallpaper.hasWallpaper;
    final pageColor = hasWallpaper ? Colors.transparent : ThemeService.scaffoldBg(context);
    final primary = ThemeService.primaryColor(context);
    final cardColor = hasWallpaper ? ThemeService.cardBg(context).withValues(alpha: .86) : (isDark ? const Color(0xFF111C20) : Colors.white);
    final borderColor = isDark ? const Color(0xFF3A4A4F) : const Color(0xFFC5D0D1);

    Widget settingsRow({required IconData icon, required String title, required String subtitle, required VoidCallback onTap, bool divider = false}) {
      return InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 81),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          decoration: divider ? BoxDecoration(border: Border(bottom: BorderSide(color: isDark ? const Color(0xFF33464D) : const Color(0xFFD7DFE0)))) : null,
          child: Row(children: [
            Container(width: 40, height: 40, decoration: BoxDecoration(color: isDark ? const Color(0xFF1C2A2F) : const Color(0xFFF1F4F4), shape: BoxShape.circle), child: Icon(icon, color: primary, size: 19)),
            const SizedBox(width: 16),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(title, style: TextStyle(color: textColor, fontSize: 14, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: isDark ? const Color(0xFFB3C0C8) : const Color(0xFF52636B), fontSize: 11.5)),
            ])),
            Icon(Icons.chevron_right_rounded, color: primary, size: 21),
          ]),
        ),
      );
    }

    return Scaffold(
      backgroundColor: pageColor,
      body: SafeArea(
        child: Column(children: [
          Container(
            height: 72,
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: borderColor, width: .8))),
            padding: const EdgeInsets.symmetric(horizontal: 13),
            child: Row(children: [
              IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.arrow_back_rounded, size: 20), style: IconButton.styleFrom(backgroundColor: isDark ? const Color(0xFF1C2A2F) : const Color(0xFFF1F3F3), foregroundColor: textColor, fixedSize: const Size(40, 40))),
              const SizedBox(width: 12),
              Text('Ajustes', style: TextStyle(color: textColor, fontSize: 18, fontWeight: FontWeight.w700)),
            ]),
          ),
          Expanded(child: Padding(
            padding: const EdgeInsets.fromLTRB(13, 20, 13, 14),
            child: Responsive.constrained(context, maxTabletWidth: 600, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Cuenta y seguridad', style: TextStyle(color: textColor, fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 9),
              Container(decoration: BoxDecoration(color: cardColor, borderRadius: BorderRadius.circular(20), border: Border.all(color: borderColor)), child: Column(children: [
                settingsRow(icon: Icons.lock_outline_rounded, title: 'Cambiar contraseña', subtitle: 'Actualiza tu clave de acceso', onTap: () => widget.onChangePassword(context), divider: true),
                settingsRow(icon: Icons.mail_outline_rounded, title: 'Cambiar correo electrónico', subtitle: widget.email, onTap: () => widget.onChangeEmail(context)),
              ])),
              const SizedBox(height: 20),
              Text('Preferencias', style: TextStyle(color: textColor, fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 9),
              Container(
                constraints: const BoxConstraints(minHeight: 98),
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                decoration: BoxDecoration(color: cardColor, borderRadius: BorderRadius.circular(20), border: Border.all(color: borderColor)),
                child: Row(children: [
                  Container(width: 40, height: 40, decoration: BoxDecoration(color: isDark ? const Color(0xFF1C2A2F) : const Color(0xFFF1F4F4), shape: BoxShape.circle), child: Icon(Icons.notifications_none_rounded, color: primary, size: 19)),
                  const SizedBox(width: 16),
                  Expanded(child: InkWell(onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NotificationsSettingsScreen())), child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text('Notificaciones', style: TextStyle(color: textColor, fontSize: 14, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text(_notificationsEnabled ? 'Activadas · Recordatorios de turno' : 'Desactivadas', maxLines: 2, style: TextStyle(color: isDark ? const Color(0xFFB3C0C8) : const Color(0xFF52636B), fontSize: 11.5)),
                  ]))),
                  const SizedBox(width: 8),
                  Switch.adaptive(value: _notificationsEnabled, onChanged: _setNotificationsEnabled, activeTrackColor: primary, activeThumbColor: Colors.white),
                ]),
              ),
              const Spacer(),
              SizedBox(height: 52, child: ElevatedButton.icon(
                onPressed: () => widget.onLogout(context),
                icon: Icon(Icons.logout_rounded, size: 18, color: isDark ? const Color(0xFFFF8A80) : const Color(0xFFB42318)),
                label: Text('Cerrar sesión', style: TextStyle(color: isDark ? const Color(0xFFFF8A80) : const Color(0xFFB42318), fontWeight: FontWeight.w700, fontSize: 13)),
                style: ElevatedButton.styleFrom(backgroundColor: isDark ? const Color(0xFF482523) : const Color(0xFFFFDAD6), elevation: 0, shape: const StadiumBorder()),
              )),
              const SizedBox(height: 30),
            ])),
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
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length > maxDigits) return oldValue;

    final formatted = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) formatted.write('.');
      formatted.write(digits[i]);
    }
    final text = formatted.toString();
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}

class _PhoneNumberFormatter extends TextInputFormatter {
  final int maxDigits;

  const _PhoneNumberFormatter({required this.maxDigits});

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length > maxDigits) return oldValue;
    final formatted = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i == 3 || (i == 6 && digits.length > 6)) formatted.write(' ');
      formatted.write(digits[i]);
    }
    final text = formatted.toString();
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}
