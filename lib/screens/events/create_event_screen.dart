import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../models/event_model.dart';
import '../../services/event_service.dart';
import '../../services/storage_service.dart';
import '../../services/theme_service.dart';
import '../../services/wallpaper_service.dart';
import '../../utils/responsive.dart';
import '../../widgets/event_image_widget.dart';

class _ShiftDraft {
  _ShiftDraft({
    required this.name,
    required this.label,
    required this.start,
    required this.end,
    required this.enabled,
    this.isCustom = false,
  });

  final String name;
  final String label;
  TimeOfDay start;
  TimeOfDay end;
  bool enabled;
  final bool isCustom;
}

class CreateEventScreen extends StatefulWidget {
  const CreateEventScreen({
    super.key,
    this.eventToEdit,
  });

  final EventModel? eventToEdit;

  @override
  State<CreateEventScreen> createState() => _CreateEventScreenState();
}

class _CreateEventScreenState extends State<CreateEventScreen> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _locationController;

  late EventModality _modality;
  late DateTime _eventDate;
  late TimeOfDay _startTime;
  late TimeOfDay _endTime;
  late bool _requiresAttendance;
  String? _eventImageUrl;
  late final List<_ShiftDraft> _shifts;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    final edit = widget.eventToEdit;
    final now = DateTime.now();

    _titleController = TextEditingController(text: edit?.title ?? '');
    _descriptionController =
        TextEditingController(text: edit?.description ?? '');
    _locationController = TextEditingController(text: edit?.location ?? '');
    _modality = edit?.modality ??
        edit?.displayModality ??
        EventModality.presencial;
    _eventImageUrl = edit?.imageUrl;
    _requiresAttendance = edit?.requiresAttendance ?? true;

    final baseStart = edit?.startDate ?? now.add(const Duration(hours: 1));
    final baseEnd = edit?.endDate ?? baseStart.add(const Duration(hours: 2));
    _eventDate = DateUtils.dateOnly(baseStart);
    _startTime = TimeOfDay(
      hour: edit != null ? baseStart.hour : baseStart.hour,
      minute: edit != null ? baseStart.minute : 0,
    );
    _endTime = TimeOfDay(
      hour: edit != null ? baseEnd.hour : (baseStart.hour + 2) % 24,
      minute: edit != null ? baseEnd.minute : 0,
    );

    if (edit == null &&
        (_endTime.hour * 60 + _endTime.minute) <=
            (_startTime.hour * 60 + _startTime.minute)) {
      _startTime = const TimeOfDay(hour: 10, minute: 0);
      _endTime = const TimeOfDay(hour: 12, minute: 0);
    }

    _shifts = _buildInitialShifts(edit);

    if (edit?.isEventosMirror == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _showMessage(
          'Este evento es gestionado por el Sistema de Eventos y no puede modificarse.',
          isError: true,
        );
      });
    }
  }

  List<_ShiftDraft> _buildInitialShifts(EventModel? edit) {
    final defaults = [
      _ShiftDraft(
        name: 'manana',
        label: 'Turno Mañana',
        start: const TimeOfDay(hour: 9, minute: 0),
        end: const TimeOfDay(hour: 13, minute: 0),
        enabled: edit == null,
      ),
      _ShiftDraft(
        name: 'tarde',
        label: 'Turno Tarde',
        start: const TimeOfDay(hour: 14, minute: 0),
        end: const TimeOfDay(hour: 18, minute: 0),
        enabled: false,
      ),
      _ShiftDraft(
        name: 'noche',
        label: 'Turno Noche',
        start: const TimeOfDay(hour: 19, minute: 0),
        end: const TimeOfDay(hour: 22, minute: 0),
        enabled: false,
      ),
    ];

    final existing = edit?.shifts ?? const <EventShift>[];
    if (existing.isEmpty) return defaults;

    for (final saved in existing) {
      final key = saved.name.trim().toLowerCase();
      final match = defaults.where((d) => d.name == key).firstOrNull;
      if (match != null) {
        match.enabled = saved.enabled;
        match.start = _parseTime(saved.startTime, fallback: match.start);
        match.end = _parseTime(saved.endTime, fallback: match.end);
      } else {
        defaults.add(
          _ShiftDraft(
            name: saved.name,
            label: saved.label.isNotEmpty ? saved.label : saved.name,
            start: _parseTime(
              saved.startTime,
              fallback: const TimeOfDay(hour: 10, minute: 0),
            ),
            end: _parseTime(
              saved.endTime,
              fallback: const TimeOfDay(hour: 12, minute: 0),
            ),
            enabled: saved.enabled,
            isCustom: true,
          ),
        );
      }
    }
    return defaults;
  }

  TimeOfDay _parseTime(String raw, {required TimeOfDay fallback}) {
    final parts = raw.split(':');
    if (parts.length < 2) return fallback;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
      return fallback;
    }
    return TimeOfDay(hour: h, minute: m);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _locationController.dispose();
    super.dispose();
  }

  String _formatDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')} / ${date.month.toString().padLeft(2, '0')} / ${date.year}';

  String _formatTime(TimeOfDay time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

  int _toMinutes(TimeOfDay t) => t.hour * 60 + t.minute;

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? const Color(0xFFDC2626) : null,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: source,
        maxWidth: 1200,
        maxHeight: 800,
        imageQuality: 82,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (!mounted) return;
      setState(() {
        _eventImageUrl = 'data:image/jpeg;base64,${base64Encode(bytes)}';
      });
    } catch (e) {
      _showMessage('No se pudo cargar la imagen: $e', isError: true);
    }
  }

  void _showImageOptions() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = ThemeService.primaryColor(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: isDark ? ThemeService.cardBg(context) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: ThemeService.cardBorder(context),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Portada del evento',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: accent.withValues(alpha: 0.14),
                  child: Icon(Icons.photo_library_outlined, color: accent),
                ),
                title: const Text('Elegir de la galería'),
                subtitle: const Text('Formato JPG o PNG'),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickImage(ImageSource.gallery);
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(
                  backgroundColor: accent.withValues(alpha: 0.14),
                  child: Icon(Icons.camera_alt_outlined, color: accent),
                ),
                title: const Text('Tomar fotografía'),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickImage(ImageSource.camera);
                },
              ),
              if (_eventImageUrl != null && _eventImageUrl!.isNotEmpty)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFFFEE2E2),
                    child: Icon(Icons.delete_outline_rounded,
                        color: Color(0xFFDC2626)),
                  ),
                  title: const Text(
                    'Quitar portada',
                    style: TextStyle(color: Color(0xFFDC2626)),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    setState(() => _eventImageUrl = null);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final first = DateTime(now.year - 1);
    final last = DateTime(now.year + 3);
    final picked = await showDatePicker(
      context: context,
      initialDate: _eventDate.isBefore(first)
          ? first
          : (_eventDate.isAfter(last) ? last : _eventDate),
      firstDate: first,
      lastDate: last,
      helpText: 'Fecha del evento',
      confirmText: 'Aceptar',
      cancelText: 'Cancelar',
    );
    if (picked != null) {
      setState(() => _eventDate = DateUtils.dateOnly(picked));
    }
  }

  Future<void> _pickTime({
    required TimeOfDay initial,
    required String helpText,
    required IconData icon,
    required ValueChanged<TimeOfDay> onPicked,
  }) async {
    final picked = await _EventTimePickerDialog.show(
      context: context,
      initialTime: initial,
      title: helpText,
      icon: icon,
    );
    if (picked != null) {
      setState(() => onPicked(picked));
    }
  }

  Future<void> _editShiftTime(_ShiftDraft shift) async {
    final startPicked = await _EventTimePickerDialog.show(
      context: context,
      initialTime: shift.start,
      title: 'Hora de inicio · ${shift.label}',
      icon: Icons.access_time_rounded,
    );
    if (startPicked == null || !mounted) return;
    final endPicked = await _EventTimePickerDialog.show(
      context: context,
      initialTime: shift.end,
      title: 'Hora de fin · ${shift.label}',
      icon: Icons.timer_outlined,
    );
    if (endPicked == null || !mounted) return;
    if (_toMinutes(endPicked) <= _toMinutes(startPicked)) {
      _showMessage(
        'La hora de fin del turno debe ser posterior al inicio.',
        isError: true,
      );
      return;
    }
    setState(() {
      shift.start = startPicked;
      shift.end = endPicked;
      shift.enabled = true;
    });
  }

  Future<void> _addCustomShift() async {
    final nameController = TextEditingController();
    var start = _startTime;
    var end = _endTime;
    if (_toMinutes(end) <= _toMinutes(start)) {
      start = const TimeOfDay(hour: 12, minute: 0);
      end = const TimeOfDay(hour: 14, minute: 0);
    }

    final created = await showDialog<_ShiftDraft>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            title: const Text('Agregar turno'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: nameController,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Nombre del turno',
                    hintText: 'Ej. Turno Especial',
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await _EventTimePickerDialog.show(
                            context: ctx,
                            initialTime: start,
                            title: 'Hora de inicio',
                            icon: Icons.access_time_rounded,
                          );
                          if (picked != null) {
                            setDialogState(() => start = picked);
                          }
                        },
                        icon: const Icon(Icons.schedule_rounded, size: 16),
                        label: Text('Inicio ${_formatTime(start)}'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await _EventTimePickerDialog.show(
                            context: ctx,
                            initialTime: end,
                            title: 'Hora de fin',
                            icon: Icons.timer_outlined,
                          );
                          if (picked != null) {
                            setDialogState(() => end = picked);
                          }
                        },
                        icon: const Icon(Icons.schedule_rounded, size: 16),
                        label: Text('Fin ${_formatTime(end)}'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () {
                  final label = nameController.text.trim();
                  if (label.isEmpty) return;
                  if (_toMinutes(end) <= _toMinutes(start)) return;
                  final slug = label
                      .toLowerCase()
                      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
                      .replaceAll(RegExp(r'^_+|_+$'), '');
                  Navigator.of(ctx).pop(
                    _ShiftDraft(
                      name: slug.isEmpty
                          ? 'custom_${DateTime.now().millisecondsSinceEpoch}'
                          : slug,
                      label: label,
                      start: start,
                      end: end,
                      enabled: true,
                      isCustom: true,
                    ),
                  );
                },
                child: const Text('Agregar'),
              ),
            ],
          );
        },
      ),
    );
    nameController.dispose();
    if (created != null && mounted) {
      setState(() => _shifts.add(created));
    }
  }

  Future<void> _submit() async {
    final currentUser =
        StorageService.currentUserNotifier.value ?? StorageService.currentUser;
    if (widget.eventToEdit == null && currentUser?.isSupervisor == true) {
      _showMessage(
        'El rol Supervisor no tiene permiso para crear eventos.',
        isError: true,
      );
      return;
    }
    if (widget.eventToEdit?.isEventosMirror == true) {
      _showMessage(
        'Este evento se administra desde el Sistema de Eventos.',
        isError: true,
      );
      return;
    }
    if (!_formKey.currentState!.validate()) return;

    if (_toMinutes(_endTime) <= _toMinutes(_startTime)) {
      _showMessage(
        'La hora de fin debe ser posterior a la hora de inicio.',
        isError: true,
      );
      return;
    }

    final enabledShifts = _shifts.where((s) => s.enabled).toList();
    if (enabledShifts.isEmpty) {
      _showMessage(
        'Selecciona al menos un turno habilitado para asistir.',
        isError: true,
      );
      return;
    }

    final start = DateTime(
      _eventDate.year,
      _eventDate.month,
      _eventDate.day,
      _startTime.hour,
      _startTime.minute,
    );
    final edit = widget.eventToEdit;
    final endDateBase = edit != null &&
            !DateUtils.isSameDay(edit.startDate, edit.endDate)
        ? _eventDate.add(
            DateUtils.dateOnly(edit.endDate)
                .difference(DateUtils.dateOnly(edit.startDate)),
          )
        : _eventDate;
    final end = DateTime(
      endDateBase.year,
      endDateBase.month,
      endDateBase.day,
      _endTime.hour,
      _endTime.minute,
    );

    final serializedShifts = _shifts
        .map(
          (s) => EventShift(
            name: s.name,
            label: s.label,
            startTime: _formatTime(s.start),
            endTime: _formatTime(s.end),
            enabled: s.enabled,
          ),
        )
        .toList();

    setState(() => _isSubmitting = true);
    try {
      if (edit != null) {
        final updated = edit.copyWith(
          title: _titleController.text.trim(),
          description: _descriptionController.text.trim(),
          location: _locationController.text.trim(),
          modality: _modality,
          startDate: start,
          endDate: end,
          requiresAttendance: _requiresAttendance,
          shifts: serializedShifts,
          imageUrl: _eventImageUrl,
          clearImageUrl: _eventImageUrl == null || _eventImageUrl!.isEmpty,
        );
        final saved = await EventService.updateEvent(updated);
        if (!mounted) return;
        Navigator.of(context).pop(saved);
      } else {
        final created = await EventService.createEvent(
          title: _titleController.text.trim(),
          description: _descriptionController.text.trim(),
          location: _locationController.text.trim(),
          startDate: start,
          endDate: end,
          type: EventType.INSTITUCIONAL,
          modality: _modality,
          requiresAttendance: _requiresAttendance,
          shifts: serializedShifts,
          imageUrl: _eventImageUrl,
          createdByName: currentUser?.fullName,
        );
        if (!mounted) return;
        Navigator.of(context).pop(created);
      }
    } catch (e) {
      _showMessage('No se pudo guardar el evento: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  IconData _shiftIcon(String name) {
    return switch (name.toLowerCase()) {
      'manana' => Icons.wb_sunny_outlined,
      'tarde' => Icons.wb_twilight_rounded,
      'noche' => Icons.nights_stay_outlined,
      _ => Icons.schedule_rounded,
    };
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
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final accent = ThemeService.primaryColor(context);
        final onAccent = accent.computeLuminance() > 0.48
            ? const Color(0xFF102027)
            : Colors.white;
        final surface = ThemeService.cardBg(context);
        final border = ThemeService.cardBorder(context);
        final scaffoldBg = ThemeService.scaffoldBg(context);
        final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
        final mutedColor =
            isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
        final fieldFill = isDark
            ? ThemeService.containerColor(context).withValues(alpha: 0.35)
            : const Color(0xFFF3F6F6);
        final isEditing = widget.eventToEdit != null;

        return Scaffold(
          backgroundColor: scaffoldBg,
          body: SafeArea(
            child: Column(
              children: [
                _buildHeader(
                  surface: surface,
                  border: border,
                  titleColor: titleColor,
                  isEditing: isEditing,
                ),
                Expanded(
                  child: Responsive.constrained(
                    context,
                    maxTabletWidth: 680,
                    child: Form(
                      key: _formKey,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                        children: [
                          _buildCoverCard(
                            surface: surface,
                            border: border,
                            accent: accent,
                            titleColor: titleColor,
                            mutedColor: mutedColor,
                            fieldFill: fieldFill,
                          ),
                          const SizedBox(height: 14),
                          _buildGeneralCard(
                            surface: surface,
                            border: border,
                            accent: accent,
                            onAccent: onAccent,
                            titleColor: titleColor,
                            mutedColor: mutedColor,
                            fieldFill: fieldFill,
                          ),
                          const SizedBox(height: 14),
                          _buildDateLocationCard(
                            surface: surface,
                            border: border,
                            accent: accent,
                            titleColor: titleColor,
                            mutedColor: mutedColor,
                            fieldFill: fieldFill,
                          ),
                          const SizedBox(height: 14),
                          _buildShiftsCard(
                            surface: surface,
                            border: border,
                            accent: accent,
                            titleColor: titleColor,
                            mutedColor: mutedColor,
                            fieldFill: fieldFill,
                          ),
                          const SizedBox(height: 14),
                          _buildQrToggleCard(
                            surface: surface,
                            border: border,
                            accent: accent,
                            titleColor: titleColor,
                            mutedColor: mutedColor,
                            fieldFill: fieldFill,
                          ),
                          const SizedBox(height: 18),
                          SizedBox(
                            height: 50,
                            child: FilledButton.icon(
                              onPressed: _isSubmitting ? null : _submit,
                              icon: _isSubmitting
                                  ? SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: onAccent,
                                      ),
                                    )
                                  : Icon(
                                      isEditing
                                          ? Icons.save_outlined
                                          : Icons.publish_rounded,
                                      size: 20,
                                    ),
                              label: Text(
                                _isSubmitting
                                    ? 'Guardando…'
                                    : (isEditing
                                        ? 'Guardar cambios'
                                        : 'Publicar evento'),
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              style: FilledButton.styleFrom(
                                backgroundColor: accent,
                                foregroundColor: onAccent,
                                elevation: 0,
                                shape: const StadiumBorder(),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeader({
    required Color surface,
    required Color border,
    required Color titleColor,
    required bool isEditing,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: surface,
        border: Border(bottom: BorderSide(color: border)),
      ),
      child: Row(
        children: [
          InkWell(
            customBorder: const CircleBorder(),
            onTap: _isSubmitting ? null : () => Navigator.of(context).pop(),
            child: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: surface,
                shape: BoxShape.circle,
                border: Border.all(color: border),
              ),
              child: Icon(
                Icons.arrow_back_rounded,
                size: 20,
                color: titleColor,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              isEditing ? 'Editar evento' : 'Crear nuevo evento',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: titleColor,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionCard({
    required Color surface,
    required Color border,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border),
      ),
      child: child,
    );
  }

  InputDecoration _fieldDecoration({
    required String hint,
    required Color fieldFill,
    required Color border,
    required Color accent,
    required Color mutedColor,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: mutedColor, fontSize: 13.5),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: fieldFill,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: accent, width: 1.4),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: Color(0xFFDC2626)),
      ),
    );
  }

  Widget _fieldLabel(String text, Color mutedColor) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: TextStyle(
          color: mutedColor,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildCoverCard({
    required Color surface,
    required Color border,
    required Color accent,
    required Color titleColor,
    required Color mutedColor,
    required Color fieldFill,
  }) {
    final hasImage =
        _eventImageUrl != null && _eventImageUrl!.trim().isNotEmpty;
    return _sectionCard(
      surface: surface,
      border: border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: hasImage
                ? GestureDetector(
                    onTap: () => EventImageWidget.showFullScreen(
                      context,
                      _eventImageUrl,
                      title: _titleController.text.trim().isNotEmpty
                          ? _titleController.text.trim()
                          : 'Portada del evento',
                    ),
                    child: EventImageWidget(
                      imageUrl: _eventImageUrl,
                      height: 148,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
                  )
                : InkWell(
                    onTap: _showImageOptions,
                    child: Container(
                      height: 124,
                      decoration: BoxDecoration(
                        color: fieldFill,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: border),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.add_photo_alternate_outlined,
                            color: accent,
                            size: 32,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Agrega una imagen de portada (opcional)',
                            style: TextStyle(color: mutedColor, fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Portada del evento',
                      style: TextStyle(
                        color: titleColor,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'Formato JPG o PNG',
                      style: TextStyle(color: mutedColor, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _isSubmitting ? null : _showImageOptions,
                icon: const Icon(Icons.add_photo_alternate_outlined, size: 17),
                label: Text(hasImage ? 'Cambiar' : 'Subir'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: titleColor,
                  side: BorderSide(color: border),
                  shape: const StadiumBorder(),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGeneralCard({
    required Color surface,
    required Color border,
    required Color accent,
    required Color onAccent,
    required Color titleColor,
    required Color mutedColor,
    required Color fieldFill,
  }) {
    return _sectionCard(
      surface: surface,
      border: border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Información general',
            style: TextStyle(
              color: titleColor,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 14),
          _fieldLabel('Nombre del evento', mutedColor),
          TextFormField(
            controller: _titleController,
            textCapitalization: TextCapitalization.sentences,
            style: TextStyle(color: titleColor, fontSize: 14),
            decoration: _fieldDecoration(
              hint: 'Ej. Workshop de Liderazgo Ágil',
              fieldFill: fieldFill,
              border: border,
              accent: accent,
              mutedColor: mutedColor,
            ),
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return 'Ingresa el nombre del evento.';
              }
              return null;
            },
          ),
          const SizedBox(height: 12),
          _fieldLabel('Descripción', mutedColor),
          TextFormField(
            controller: _descriptionController,
            minLines: 3,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            style: TextStyle(color: titleColor, fontSize: 14),
            decoration: _fieldDecoration(
              hint: 'Describe brevemente la sesión o agenda del evento.',
              fieldFill: fieldFill,
              border: border,
              accent: accent,
              mutedColor: mutedColor,
            ),
          ),
          const SizedBox(height: 12),
          _fieldLabel('Modalidad', mutedColor),
          Row(
            children: [
              for (var i = 0; i < EventModality.values.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: _buildModalityPill(
                    EventModality.values[i],
                    accent: accent,
                    onAccent: onAccent,
                    titleColor: titleColor,
                    fieldFill: fieldFill,
                    border: border,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildModalityPill(
    EventModality option, {
    required Color accent,
    required Color onAccent,
    required Color titleColor,
    required Color fieldFill,
    required Color border,
  }) {
    final selected = _modality == option;
    return InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: _isSubmitting ? null : () => setState(() => _modality = option),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: selected ? accent : fieldFill,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: selected ? accent : border),
        ),
        child: Text(
          option.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: selected ? onAccent : titleColor,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildDateLocationCard({
    required Color surface,
    required Color border,
    required Color accent,
    required Color titleColor,
    required Color mutedColor,
    required Color fieldFill,
  }) {
    Widget pickerField({
      required String value,
      required IconData icon,
      required VoidCallback onTap,
    }) {
      return InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: _isSubmitting ? null : onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            color: fieldFill,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: titleColor,
                    fontSize: 14,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(icon, size: 18, color: mutedColor),
            ],
          ),
        ),
      );
    }

    return _sectionCard(
      surface: surface,
      border: border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Fecha y ubicación',
            style: TextStyle(
              color: titleColor,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 14),
          _fieldLabel('Fecha', mutedColor),
          pickerField(
            value: _formatDate(_eventDate),
            icon: Icons.calendar_today_outlined,
            onTap: _pickDate,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _fieldLabel('Hora inicio', mutedColor),
                    pickerField(
                      value: _formatTime(_startTime),
                      icon: Icons.access_time_rounded,
                      onTap: () => _pickTime(
                        initial: _startTime,
                        helpText: 'Hora de inicio',
                        icon: Icons.access_time_rounded,
                        onPicked: (t) => _startTime = t,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _fieldLabel('Hora fin', mutedColor),
                    pickerField(
                      value: _formatTime(_endTime),
                      icon: Icons.access_time_rounded,
                      onTap: () => _pickTime(
                        initial: _endTime,
                        helpText: 'Hora de fin',
                        icon: Icons.timer_outlined,
                        onPicked: (t) => _endTime = t,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _fieldLabel('Ubicación o enlace', mutedColor),
          TextFormField(
            controller: _locationController,
            textCapitalization: TextCapitalization.sentences,
            style: TextStyle(color: titleColor, fontSize: 14),
            decoration: _fieldDecoration(
              hint: _modality == EventModality.virtual
                  ? 'Ej. Enlace de Google Meet o Zoom'
                  : 'Ej. Sala Innovación - Piso 3 o enlace',
              fieldFill: fieldFill,
              border: border,
              accent: accent,
              mutedColor: mutedColor,
            ),
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return 'Ingresa la ubicación o enlace del evento.';
              }
              return null;
            },
          ),
        ],
      ),
    );
  }

  Widget _buildShiftsCard({
    required Color surface,
    required Color border,
    required Color accent,
    required Color titleColor,
    required Color mutedColor,
    required Color fieldFill,
  }) {
    return _sectionCard(
      surface: surface,
      border: border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Turnos',
                      style: TextStyle(
                        color: titleColor,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Selecciona los turnos habilitados para asistir',
                      style: TextStyle(color: mutedColor, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _isSubmitting ? null : _addCustomShift,
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('Agregar'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: titleColor,
                  side: BorderSide(color: border),
                  shape: const StadiumBorder(),
                  visualDensity: VisualDensity.compact,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < _shifts.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            _buildShiftRow(
              _shifts[i],
              accent: accent,
              border: border,
              titleColor: titleColor,
              mutedColor: mutedColor,
              fieldFill: fieldFill,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildShiftRow(
    _ShiftDraft shift, {
    required Color accent,
    required Color border,
    required Color titleColor,
    required Color mutedColor,
    required Color fieldFill,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: _isSubmitting
          ? null
          : () => setState(() => shift.enabled = !shift.enabled),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: shift.enabled ? accent.withValues(alpha: 0.04) : fieldFill,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: shift.enabled ? accent : border,
            width: shift.enabled ? 1.3 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              _shiftIcon(shift.name),
              size: 20,
              color: shift.enabled ? accent : mutedColor,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    shift.label,
                    style: TextStyle(
                      color: titleColor,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  InkWell(
                    onTap: _isSubmitting ? null : () => _editShiftTime(shift),
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${_formatTime(shift.start)} - ${_formatTime(shift.end)}',
                            style: TextStyle(
                              color: mutedColor,
                              fontSize: 12,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.edit_outlined,
                            size: 12,
                            color: mutedColor,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (shift.isCustom)
              IconButton(
                tooltip: 'Eliminar turno',
                visualDensity: VisualDensity.compact,
                onPressed: _isSubmitting
                    ? null
                    : () => setState(() => _shifts.remove(shift)),
                icon: Icon(Icons.close_rounded, size: 17, color: mutedColor),
              ),
            Checkbox(
              value: shift.enabled,
              activeColor: accent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(5),
              ),
              onChanged: _isSubmitting
                  ? null
                  : (v) => setState(() => shift.enabled = v ?? false),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQrToggleCard({
    required Color surface,
    required Color border,
    required Color accent,
    required Color titleColor,
    required Color mutedColor,
    required Color fieldFill,
  }) {
    return _sectionCard(
      surface: surface,
      border: border,
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: fieldFill,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.qr_code_2_rounded, color: accent, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Generar QR al publicar',
                  style: TextStyle(
                    color: titleColor,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  'Habilita el registro inmediato',
                  style: TextStyle(color: mutedColor, fontSize: 12),
                ),
              ],
            ),
          ),
          Switch(
            value: _requiresAttendance,
            activeTrackColor: accent,
            onChanged: _isSubmitting
                ? null
                : (v) => setState(() => _requiresAttendance = v),
          ),
        ],
      ),
    );
  }
}

class _EventTimePickerDialog extends StatefulWidget {
  const _EventTimePickerDialog({
    required this.initialTime,
    required this.title,
    required this.icon,
  });

  final TimeOfDay initialTime;
  final String title;
  final IconData icon;

  static Future<TimeOfDay?> show({
    required BuildContext context,
    required TimeOfDay initialTime,
    required String title,
    required IconData icon,
  }) {
    return showDialog<TimeOfDay>(
      context: context,
      barrierDismissible: true,
      builder: (_) => _EventTimePickerDialog(
        initialTime: initialTime,
        title: title,
        icon: icon,
      ),
    );
  }

  @override
  State<_EventTimePickerDialog> createState() => _EventTimePickerDialogState();
}

class _EventTimePickerDialogState extends State<_EventTimePickerDialog> {
  late int _hour;
  late int _minute;
  bool _editingMinutes = false;
  late final TextEditingController _hourController;
  late final TextEditingController _minuteController;
  final FocusNode _hourFocus = FocusNode();
  final FocusNode _minuteFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _hour = widget.initialTime.hour;
    _minute = widget.initialTime.minute;
    _hourController =
        TextEditingController(text: _hour.toString().padLeft(2, '0'));
    _minuteController =
        TextEditingController(text: _minute.toString().padLeft(2, '0'));
    _hourFocus.addListener(() {
      if (_hourFocus.hasFocus && mounted) {
        setState(() => _editingMinutes = false);
      }
      if (!_hourFocus.hasFocus) _syncControllers();
    });
    _minuteFocus.addListener(() {
      if (_minuteFocus.hasFocus && mounted) {
        setState(() => _editingMinutes = true);
      }
      if (!_minuteFocus.hasFocus) _syncControllers();
    });
  }

  @override
  void dispose() {
    _hourController.dispose();
    _minuteController.dispose();
    _hourFocus.dispose();
    _minuteFocus.dispose();
    super.dispose();
  }

  void _syncControllers() {
    final hText = _hour.toString().padLeft(2, '0');
    final mText = _minute.toString().padLeft(2, '0');
    if (_hourController.text != hText) _hourController.text = hText;
    if (_minuteController.text != mText) _minuteController.text = mText;
  }

  void _stepHour(int delta) {
    setState(() {
      _editingMinutes = false;
      _hour = (_hour + delta) % 24;
      if (_hour < 0) _hour += 24;
      _syncControllers();
    });
  }

  void _stepMinute(int delta) {
    setState(() {
      _editingMinutes = true;
      _minute = (_minute + delta) % 60;
      if (_minute < 0) _minute += 60;
      _syncControllers();
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = ThemeService.primaryColor(context);
    final onAccent = accent.computeLuminance() > 0.48
        ? const Color(0xFF102027)
        : Colors.white;
    final surface = ThemeService.cardBg(context);
    final border = ThemeService.cardBorder(context);
    final titleColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final mutedColor =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final panelBg = isDark
        ? ThemeService.containerColor(context).withValues(alpha: 0.32)
        : const Color(0xFFF3F6F6);
    final pillBg = isDark ? const Color(0xFF111B20) : Colors.white;

    Widget buildColumn({
      required String semanticPrefix,
      required TextEditingController controller,
      required FocusNode focusNode,
      required bool active,
      required VoidCallback onUp,
      required VoidCallback onDown,
      required ValueChanged<String> onChanged,
      required VoidCallback onTap,
    }) {
      Widget arrowButton(IconData icon, String tooltip, VoidCallback onPressed) {
        return Material(
          color: pillBg,
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onPressed,
            child: Container(
              width: 44,
              height: 28,
              decoration: ShapeDecoration(
                shape: StadiumBorder(side: BorderSide(color: border)),
              ),
              child: Icon(icon, size: 18, color: mutedColor),
            ),
          ),
        );
      }

      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          arrowButton(
            Icons.keyboard_arrow_up_rounded,
            'Subir $semanticPrefix',
            onUp,
          ),
          const SizedBox(height: 10),
          GestureDetector(
            onTap: onTap,
            child: Container(
              width: 72,
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: pillBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: active ? accent : border,
                  width: active ? 1.6 : 1,
                ),
              ),
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(2),
                ],
                onTap: onTap,
                onChanged: onChanged,
                style: TextStyle(
                  color: titleColor,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  isCollapsed: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          arrowButton(
            Icons.keyboard_arrow_down_rounded,
            'Bajar $semanticPrefix',
            onDown,
          ),
        ],
      );
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 332),
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.14),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(widget.icon, size: 18, color: accent),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: titleColor,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => Navigator.of(context).pop(),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: panelBg,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.close_rounded,
                        size: 17,
                        color: mutedColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 14),
                decoration: BoxDecoration(
                  color: panelBg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: border),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    buildColumn(
                      semanticPrefix: 'hora',
                      controller: _hourController,
                      focusNode: _hourFocus,
                      active: !_editingMinutes,
                      onUp: () => _stepHour(1),
                      onDown: () => _stepHour(-1),
                      onTap: () => setState(() => _editingMinutes = false),
                      onChanged: (raw) {
                        final parsed = int.tryParse(raw);
                        if (parsed != null) {
                          _hour = parsed.clamp(0, 23);
                        }
                      },
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        ':',
                        style: TextStyle(
                          color: titleColor,
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    buildColumn(
                      semanticPrefix: 'minutos',
                      controller: _minuteController,
                      focusNode: _minuteFocus,
                      active: _editingMinutes,
                      onUp: () => _stepMinute(1),
                      onDown: () => _stepMinute(-1),
                      onTap: () => setState(() => _editingMinutes = true),
                      onChanged: (raw) {
                        final parsed = int.tryParse(raw);
                        if (parsed != null) {
                          _minute = parsed.clamp(0, 59);
                        }
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      backgroundColor: panelBg,
                      foregroundColor: titleColor,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      shape: const StadiumBorder(),
                    ),
                    child: const Text(
                      'Cancelar',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () {
                      final h = int.tryParse(_hourController.text) ?? _hour;
                      final m = int.tryParse(_minuteController.text) ?? _minute;
                      Navigator.of(context).pop(
                        TimeOfDay(
                          hour: h.clamp(0, 23),
                          minute: m.clamp(0, 59),
                        ),
                      );
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: onAccent,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 10,
                      ),
                      shape: const StadiumBorder(),
                    ),
                    child: const Text(
                      'Confirmar',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
