import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../utils/responsive.dart';
import '../../models/attendance_model.dart';
import '../../models/user_model.dart';
import '../../services/storage_service.dart';
import '../../services/attendance_service.dart';
import '../../services/pdf_report_service.dart';
import '../../services/connectivity_service.dart';
import '../../widgets/app_cached_avatar.dart';
import '../../services/theme_service.dart';
import '../../services/wallpaper_service.dart';
import '../../widgets/modern_time_picker_dialog.dart';

class AttendanceTab extends StatefulWidget {
  const AttendanceTab({super.key});

  @override
  State<AttendanceTab> createState() => _AttendanceTabState();
}

class _AttendanceTabState extends State<AttendanceTab> {
  List<AttendanceModel> _myRecords = [];
  List<AttendanceModel> _allRecords = [];
  bool _isLoadingMy = true;
  bool _isLoadingAll = false;
  bool _hasFetchedAll = false;
  bool _allRecordsServerConfirmed = false;
  bool _hasFetchedMy = false;
  bool _isGeneratingPdf = false;

  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  // Filtros visuales del diseño (Todos / Mañana / Tarde) y mes seleccionado
  String _selectedShiftFilter = 'Todos';
  DateTime _selectedMonth = DateTime(DateTime.now().year, DateTime.now().month);
  String _selectedSupervisorScope = 'Todo';
  int _selectedHistoryYear = DateTime.now().year;
  int? _selectedHistoryMonth;
  Timer? _allRecordsRefreshTimer;

  Color _cardBg(BuildContext context) {
    final hasWallpaper = WallpaperService.currentWallpaper.hasWallpaper;
    return hasWallpaper
        ? ThemeService.cardBg(context).withValues(alpha: 0.85)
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
  void initState() {
    super.initState();
    // 1. Carga inmediata de registros guardados localmente (0 ms)
    _myRecords = AttendanceService.getCachedMyRecords();
    _allRecords = AttendanceService.getCachedAllRecords();
    _isLoadingMy = _myRecords.isEmpty;
    _isLoadingAll = _allRecords.isEmpty;

    final user =
        StorageService.currentUserNotifier.value ?? StorageService.currentUser;
    final canManage = user?.canManageAttendanceQr == true;
    if (canManage) {
      _loadAllRecords();
      _loadMyRecords();
      if (user?.isSupervisor == true) {
        _allRecordsRefreshTimer = Timer.periodic(const Duration(minutes: 1), (_) {
          if (mounted && !_isLoadingAll) _loadAllRecords();
        });
      }
    } else {
      _loadMyRecords();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _allRecordsRefreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadMyRecords() async {
    if (_myRecords.isEmpty) {
      setState(() => _isLoadingMy = true);
    }
    try {
      final records = await AttendanceService.getMyRecords();
      if (mounted) {
        setState(() {
          _myRecords = records;
          _isLoadingMy = false;
          _hasFetchedMy = true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoadingMy = false;
          _hasFetchedMy = true;
        });
      }
    }
  }

  Future<void> _loadAllRecords() async {
    if (mounted) {
      setState(() {
        _isLoadingAll = true;
        _allRecordsServerConfirmed = false;
      });
    }
    try {
      final records = await AttendanceService.refreshAllRecordsFromServer();
      if (mounted) {
        setState(() {
          _allRecords = records;
          _isLoadingAll = false;
          _hasFetchedAll = true;
          _allRecordsServerConfirmed = true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoadingAll = false;
          _hasFetchedAll = true;
          _allRecordsServerConfirmed = false;
        });
      }
    }
  }

  Future<void> _exportPdfReport() async {
    final user = StorageService.currentUserNotifier.value;
    if (user == null) return;

    if (_allRecords.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No hay registros de asistencias para exportar.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    setState(() => _isGeneratingPdf = true);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Generando Reporte Oficial PDF del IIAP...'),
        duration: Duration(seconds: 2),
      ),
    );

    try {
      final savedName = await PdfReportService.exportReport(
        records: _allRecords,
        currentUser: user,
      );
      _showSavedReport(savedName);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al generar PDF: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isGeneratingPdf = false);
      }
    }
  }

  Future<void> _exportSupervisorPdfReport(UserModel user) async {
    final scope = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: ThemeService.cardBg(context),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Padding(
              padding: EdgeInsets.only(left: 4, bottom: 8),
              child: Text('Generar reporte PDF', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ),
            ListTile(
              leading: const Icon(Icons.groups_rounded),
              title: const Text('Todo el equipo y tú'),
              subtitle: const Text('Incluye tus asistencias'),
              onTap: () => Navigator.pop(sheetContext, 'all'),
            ),
            ListTile(
              leading: const Icon(Icons.person_rounded),
              title: const Text('Solo tú'),
              subtitle: const Text('Solo asistencias tuyas'),
              onTap: () => Navigator.pop(sheetContext, 'supervisor'),
            ),
            ListTile(
              leading: const Icon(Icons.group_outlined),
              title: const Text('Solo el Equipo'),
              subtitle: const Text('Solo asistencias del Equipo'),
              onTap: () => Navigator.pop(sheetContext, 'team'),
            ),
          ]),
        ),
      ),
    );
    if (scope == null || !mounted) return;

    final records = switch (scope) {
      'supervisor' => _allRecords.where((record) => record.userId == user.id).toList(),
      'team' => _allRecords.where((record) => record.userId != user.id).toList(),
      _ => List<AttendanceModel>.of(_allRecords),
    };
    if (records.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No hay asistencias para el alcance seleccionado.')),
      );
      return;
    }

    final scopeLabel = switch (scope) {
      'supervisor' => 'Solo Supervisor',
      'team' => 'Solo equipo',
      _ => 'Equipo completo',
    };
    setState(() => _isGeneratingPdf = true);
    try {
      final savedName = await PdfReportService.exportReport(
        records: records,
        currentUser: user,
        reportScope: scopeLabel,
      );
      _showSavedReport(savedName);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error al generar PDF: $error'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _isGeneratingPdf = false);
    }
  }

  void _showSavedReport(String? fileName) {
    if (!mounted || fileName == null) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text('PDF guardado: $fileName')));
  }

  Future<void> _showManualAttendanceDialog() async {
    final primary = ThemeService.primaryColor(context);
    final dniController = TextEditingController();
    AttendanceType selectedType = AttendanceType.CHECK_IN;
    AttendanceShift selectedShift = DateTime.now().hour < 13
        ? AttendanceShift.MORNING
        : AttendanceShift.AFTERNOON;
    bool isSubmitting = false;

    await showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final dialogBg = isDark ? const Color(0xFF0F172A) : Colors.white;
          final surfaceBg =
              isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);
          final borderCol =
              isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
          final textMuted =
              isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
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
                        color: primary.withValues(alpha: isDark ? 0.12 : 0.08),
                        border: Border(
                            bottom: BorderSide(color: borderCol, width: 0.8)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: primary.withValues(
                                  alpha: isDark ? 0.25 : 0.15),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: primary.withValues(alpha: 0.35),
                                width: 1,
                              ),
                            ),
                            child: Icon(Icons.assignment_ind_rounded,
                                color: primary, size: 22),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Marcación Manual',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Registro excepcional de asistencia',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: textMuted,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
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
                              'DNI del Colaborador *',
                              style: TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: dniController,
                              keyboardType: TextInputType.number,
                              maxLength: 8,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly
                              ],
                              onChanged: (_) => setDialogState(() {}),
                              decoration: InputDecoration(
                                hintText: 'Ingrese los 8 dígitos del DNI',
                                hintStyle: TextStyle(
                                  fontSize: 12.5,
                                  color: isDark
                                      ? Colors.grey[500]
                                      : Colors.grey[400],
                                ),
                                prefixIcon:
                                    const Icon(Icons.badge_outlined, size: 20),
                                suffixIcon: dniController.text.trim().length ==
                                        8
                                    ? const Icon(Icons.check_circle_rounded,
                                        color: Color(0xFF10B981), size: 20)
                                    : null,
                                filled: true,
                                fillColor: surfaceBg,
                                counterText: '',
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
                                  borderSide:
                                      BorderSide(color: primary, width: 1.5),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 12),
                              ),
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              'Turno de la Jornada *',
                              style: TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: InkWell(
                                    onTap: () => setDialogState(() =>
                                        selectedShift =
                                            AttendanceShift.MORNING),
                                    borderRadius: BorderRadius.circular(12),
                                    child: AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 150),
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 10),
                                      decoration: BoxDecoration(
                                        color: selectedShift ==
                                                AttendanceShift.MORNING
                                            ? const Color(0xFF3B82F6)
                                                .withValues(
                                                    alpha: isDark ? 0.22 : 0.12)
                                            : surfaceBg,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: selectedShift ==
                                                  AttendanceShift.MORNING
                                              ? const Color(0xFF3B82F6)
                                              : borderCol,
                                          width: selectedShift ==
                                                  AttendanceShift.MORNING
                                              ? 1.5
                                              : 1,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            Icons.wb_sunny_rounded,
                                            size: 16,
                                            color: selectedShift ==
                                                    AttendanceShift.MORNING
                                                ? const Color(0xFF3B82F6)
                                                : textMuted,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            'MAÑANA',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: selectedShift ==
                                                      AttendanceShift.MORNING
                                                  ? const Color(0xFF3B82F6)
                                                  : textMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: InkWell(
                                    onTap: () => setDialogState(() =>
                                        selectedShift =
                                            AttendanceShift.AFTERNOON),
                                    borderRadius: BorderRadius.circular(12),
                                    child: AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 150),
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 10),
                                      decoration: BoxDecoration(
                                        color: selectedShift ==
                                                AttendanceShift.AFTERNOON
                                            ? const Color(0xFFF59E0B)
                                                .withValues(
                                                    alpha: isDark ? 0.22 : 0.12)
                                            : surfaceBg,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: selectedShift ==
                                                  AttendanceShift.AFTERNOON
                                              ? const Color(0xFFF59E0B)
                                              : borderCol,
                                          width: selectedShift ==
                                                  AttendanceShift.AFTERNOON
                                              ? 1.5
                                              : 1,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            Icons.nights_stay_rounded,
                                            size: 16,
                                            color: selectedShift ==
                                                    AttendanceShift.AFTERNOON
                                                ? const Color(0xFFF59E0B)
                                                : textMuted,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            'TARDE',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: selectedShift ==
                                                      AttendanceShift.AFTERNOON
                                                  ? const Color(0xFFF59E0B)
                                                  : textMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            const Text(
                              'Tipo de Marcación *',
                              style: TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: InkWell(
                                    onTap: () => setDialogState(() =>
                                        selectedType = AttendanceType.CHECK_IN),
                                    borderRadius: BorderRadius.circular(12),
                                    child: AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 150),
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 10),
                                      decoration: BoxDecoration(
                                        color: selectedType ==
                                                AttendanceType.CHECK_IN
                                            ? const Color(0xFF10B981)
                                                .withValues(
                                                    alpha: isDark ? 0.22 : 0.12)
                                            : surfaceBg,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: selectedType ==
                                                  AttendanceType.CHECK_IN
                                              ? const Color(0xFF10B981)
                                              : borderCol,
                                          width: selectedType ==
                                                  AttendanceType.CHECK_IN
                                              ? 1.5
                                              : 1,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            Icons.login_rounded,
                                            size: 17,
                                            color: selectedType ==
                                                    AttendanceType.CHECK_IN
                                                ? const Color(0xFF10B981)
                                                : textMuted,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            'ENTRADA',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: selectedType ==
                                                      AttendanceType.CHECK_IN
                                                  ? const Color(0xFF10B981)
                                                  : textMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: InkWell(
                                    onTap: () => setDialogState(() =>
                                        selectedType =
                                            AttendanceType.CHECK_OUT),
                                    borderRadius: BorderRadius.circular(12),
                                    child: AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 150),
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 10),
                                      decoration: BoxDecoration(
                                        color: selectedType ==
                                                AttendanceType.CHECK_OUT
                                            ? const Color(0xFFF97316)
                                                .withValues(
                                                    alpha: isDark ? 0.22 : 0.12)
                                            : surfaceBg,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: selectedType ==
                                                  AttendanceType.CHECK_OUT
                                              ? const Color(0xFFF97316)
                                              : borderCol,
                                          width: selectedType ==
                                                  AttendanceType.CHECK_OUT
                                              ? 1.5
                                              : 1,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            Icons.logout_rounded,
                                            size: 17,
                                            color: selectedType ==
                                                    AttendanceType.CHECK_OUT
                                                ? const Color(0xFFF97316)
                                                : textMuted,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            'SALIDA',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: selectedType ==
                                                      AttendanceType.CHECK_OUT
                                                  ? const Color(0xFFF97316)
                                                  : textMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
                      decoration: BoxDecoration(
                        color: surfaceBg,
                        border: Border(
                            top: BorderSide(color: borderCol, width: 0.8)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: isSubmitting
                                  ? null
                                  : () => Navigator.of(ctx).pop(),
                              style: OutlinedButton.styleFrom(
                                side: BorderSide(color: borderCol),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12)),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                              ),
                              child: Text(
                                'Cancelar',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: isDark
                                      ? Colors.grey[300]
                                      : Colors.grey[700],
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
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12)),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                elevation: 0,
                              ),
                              icon: isSubmitting
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                          color: Colors.white, strokeWidth: 2),
                                    )
                                  : const Icon(Icons.how_to_reg_rounded,
                                      size: 18),
                              label: const Text(
                                'Registrar Asistencia',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              onPressed: isSubmitting
                                  ? null
                                  : () async {
                                      final dni = dniController.text.trim();
                                      final scaffoldMessenger =
                                          ScaffoldMessenger.of(context);
                                      final nav = Navigator.of(ctx);
                                      if (!RegExp(r'^\d{8}$').hasMatch(dni)) {
                                        scaffoldMessenger.showSnackBar(
                                          const SnackBar(
                                              content: Text(
                                                  'El DNI debe tener 8 dígitos numéricos.')),
                                        );
                                        return;
                                      }
                                      setDialogState(() => isSubmitting = true);

                                      try {
                                        final res = await AttendanceService
                                            .registerManualAttendance(
                                          dni: dni,
                                          type: selectedType.name,
                                          shift: selectedShift.name,
                                          observation: '',
                                        );
                                        nav.pop();
                                        scaffoldMessenger.showSnackBar(
                                          SnackBar(
                                            content: Text(
                                                res['message']?.toString() ??
                                                    'Asistencia registrada con éxito.'),
                                            backgroundColor: Colors.green,
                                          ),
                                        );
                                        if (mounted) {
                                          _loadAllRecords();
                                          _loadMyRecords();
                                        }
                                      } catch (e) {
                                        setDialogState(
                                            () => isSubmitting = false);
                                        scaffoldMessenger.showSnackBar(
                                          SnackBar(
                                            content: Text('Error: $e'),
                                            backgroundColor: Colors.red,
                                          ),
                                        );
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

    dniController.dispose();
  }

  Future<void> _showEditJourneyDialog(ShiftJourneyRecord journey) async {
    final primary = ThemeService.primaryColor(context);
    final isMorning = journey.shift == AttendanceShift.MORNING;

    TimeOfDay inTime = journey.checkIn != null
        ? TimeOfDay.fromDateTime(journey.checkIn!.timestamp)
        : TimeOfDay(hour: isMorning ? 8 : 14, minute: 0);

    TimeOfDay outTime = journey.checkOut != null
        ? TimeOfDay.fromDateTime(journey.checkOut!.timestamp)
        : TimeOfDay(hour: isMorning ? 13 : 18, minute: isMorning ? 0 : 30);

    bool enableCheckIn = true;
    bool enableCheckOut = journey.checkOut != null ||
        (journey.checkIn != null && journey.isPendingCheckOut);

    AttendanceStatus inStatus =
        journey.checkIn?.status ?? AttendanceStatus.ON_TIME;
    bool isSubmitting = false;

    String formatTimeOfDay(TimeOfDay t) {
      final hour = t.hourOfPeriod == 0 ? 12 : t.hourOfPeriod;
      final minute = t.minute.toString().padLeft(2, '0');
      final period = t.period == DayPeriod.am ? 'a. m.' : 'p. m.';
      return '${hour.toString().padLeft(2, '0')}:$minute $period';
    }

    await showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final dialogBg = isDark ? const Color(0xFF0F172A) : Colors.white;
          final surfaceBg =
              isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);
          final borderCol =
              isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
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
                        color: primary.withValues(alpha: isDark ? 0.12 : 0.08),
                        border: Border(
                            bottom: BorderSide(color: borderCol, width: 0.8)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: primary.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(Icons.edit_calendar_rounded,
                                color: primary, size: 22),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Editar Horarios de Asistencia',
                                  style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  journey.userName ?? 'Colaborador',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: primary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded, size: 20),
                            onPressed: () => Navigator.of(ctx).pop(),
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 9, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: surfaceBg,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: borderCol),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.calendar_today_rounded,
                                          size: 12, color: Colors.grey),
                                      const SizedBox(width: 5),
                                      Text(
                                        'Fecha: ${journey.workDate}',
                                        style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600),
                                      ),
                                    ],
                                  ),
                                ),
                                if (journey.userDocument != null &&
                                    journey.userDocument!.isNotEmpty)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 9, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: surfaceBg,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: borderCol),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.badge_rounded,
                                            size: 12, color: Colors.grey),
                                        const SizedBox(width: 5),
                                        Text(
                                          'DNI: ${journey.userDocument}',
                                          style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600),
                                        ),
                                      ],
                                    ),
                                  ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 9, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: isMorning
                                        ? const Color(0xFF2563EB)
                                            .withValues(alpha: 0.15)
                                        : const Color(0xFFD97706)
                                            .withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: isMorning
                                          ? const Color(0xFF2563EB)
                                              .withValues(alpha: 0.4)
                                          : const Color(0xFFD97706)
                                              .withValues(alpha: 0.4),
                                    ),
                                  ),
                                  child: Text(
                                    journey.shift == AttendanceShift.MORNING
                                        ? 'Turno Mañana'
                                        : 'Turno Tarde',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: isMorning
                                          ? const Color(0xFF3B82F6)
                                          : const Color(0xFFF59E0B),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            Container(
                              padding: const EdgeInsets.all(13),
                              decoration: BoxDecoration(
                                color: enableCheckIn
                                    ? const Color(0xFF10B981).withValues(
                                        alpha: isDark ? 0.08 : 0.05)
                                    : surfaceBg,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: enableCheckIn
                                      ? const Color(0xFF10B981)
                                          .withValues(alpha: 0.4)
                                      : borderCol,
                                  width: 1.2,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  InkWell(
                                    onTap: () => setDialogState(
                                        () => enableCheckIn = !enableCheckIn),
                                    borderRadius: BorderRadius.circular(8),
                                    child: Row(
                                      children: [
                                        SizedBox(
                                          width: 24,
                                          height: 24,
                                          child: Checkbox(
                                            value: enableCheckIn,
                                            activeColor:
                                                const Color(0xFF10B981),
                                            shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(5)),
                                            onChanged: (v) => setDialogState(
                                                () =>
                                                    enableCheckIn = v ?? true),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        const Icon(Icons.login_rounded,
                                            size: 17,
                                            color: Color(0xFF10B981)),
                                        const SizedBox(width: 6),
                                        const Expanded(
                                          child: Text(
                                            'Entrada (Ingreso)',
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 13.5),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (enableCheckIn) ...[
                                    const SizedBox(height: 10),
                                    InkWell(
                                      borderRadius: BorderRadius.circular(10),
                                      onTap: () async {
                                        final picked =
                                            await ModernTimePickerDialog.show(
                                          context: context,
                                          initialTime: inTime,
                                          title: 'Hora de Entrada',
                                          subtitle:
                                              'Ingreso de ${journey.userName ?? "colaborador"}',
                                          primaryColor:
                                              const Color(0xFF10B981),
                                        );
                                        if (picked != null) {
                                          setDialogState(() => inTime = picked);
                                        }
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 14, vertical: 10),
                                        decoration: BoxDecoration(
                                          color: isDark
                                              ? const Color(0xFF0F172A)
                                              : Colors.white,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                              color: const Color(0xFF10B981)
                                                  .withValues(alpha: 0.35)),
                                        ),
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Row(
                                              children: [
                                                const Icon(
                                                    Icons.access_time_rounded,
                                                    size: 18,
                                                    color: Color(0xFF10B981)),
                                                const SizedBox(width: 8),
                                                Text(
                                                  formatTimeOfDay(inTime),
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 15,
                                                    letterSpacing: 0.3,
                                                  ),
                                                ),
                                              ],
                                            ),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 3),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF10B981)
                                                    .withValues(alpha: 0.15),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: const Text(
                                                'Cambiar',
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.bold,
                                                  color: Color(0xFF10B981),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: InkWell(
                                            onTap: () => setDialogState(() =>
                                                inStatus =
                                                    AttendanceStatus.ON_TIME),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            child: AnimatedContainer(
                                              duration: const Duration(
                                                  milliseconds: 150),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      vertical: 8),
                                              decoration: BoxDecoration(
                                                color: inStatus ==
                                                        AttendanceStatus.ON_TIME
                                                    ? const Color(0xFF10B981)
                                                    : surfaceBg,
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                border: Border.all(
                                                  color: inStatus ==
                                                          AttendanceStatus
                                                              .ON_TIME
                                                      ? const Color(0xFF10B981)
                                                      : borderCol,
                                                ),
                                              ),
                                              alignment: Alignment.center,
                                              child: Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                children: [
                                                  Icon(
                                                    Icons.check_circle_rounded,
                                                    size: 14,
                                                    color: inStatus ==
                                                            AttendanceStatus
                                                                .ON_TIME
                                                        ? Colors.white
                                                        : const Color(
                                                            0xFF10B981),
                                                  ),
                                                  const SizedBox(width: 5),
                                                  Text(
                                                    'Puntual',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: inStatus ==
                                                              AttendanceStatus
                                                                  .ON_TIME
                                                          ? Colors.white
                                                          : (isDark
                                                              ? Colors.white70
                                                              : Colors.black87),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: InkWell(
                                            onTap: () => setDialogState(() =>
                                                inStatus =
                                                    AttendanceStatus.LATE),
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            child: AnimatedContainer(
                                              duration: const Duration(
                                                  milliseconds: 150),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      vertical: 8),
                                              decoration: BoxDecoration(
                                                color: inStatus ==
                                                        AttendanceStatus.LATE
                                                    ? const Color(0xFFF59E0B)
                                                    : surfaceBg,
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                border: Border.all(
                                                  color: inStatus ==
                                                          AttendanceStatus.LATE
                                                      ? const Color(0xFFF59E0B)
                                                      : borderCol,
                                                ),
                                              ),
                                              alignment: Alignment.center,
                                              child: Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                children: [
                                                  Icon(
                                                    Icons.warning_amber_rounded,
                                                    size: 14,
                                                    color: inStatus ==
                                                            AttendanceStatus
                                                                .LATE
                                                        ? Colors.white
                                                        : const Color(
                                                            0xFFF59E0B),
                                                  ),
                                                  const SizedBox(width: 5),
                                                  Text(
                                                    'Tardanza',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: inStatus ==
                                                              AttendanceStatus
                                                                  .LATE
                                                          ? Colors.white
                                                          : (isDark
                                                              ? Colors.white70
                                                              : Colors.black87),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(13),
                              decoration: BoxDecoration(
                                color: enableCheckOut
                                    ? const Color(0xFFF59E0B).withValues(
                                        alpha: isDark ? 0.08 : 0.05)
                                    : surfaceBg,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: enableCheckOut
                                      ? const Color(0xFFF59E0B)
                                          .withValues(alpha: 0.4)
                                      : borderCol,
                                  width: 1.2,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  InkWell(
                                    onTap: () => setDialogState(
                                        () => enableCheckOut = !enableCheckOut),
                                    borderRadius: BorderRadius.circular(8),
                                    child: Row(
                                      children: [
                                        SizedBox(
                                          width: 24,
                                          height: 24,
                                          child: Checkbox(
                                            value: enableCheckOut,
                                            activeColor:
                                                const Color(0xFFF59E0B),
                                            shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(5)),
                                            onChanged: (v) => setDialogState(
                                                () => enableCheckOut =
                                                    v ?? false),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        const Icon(Icons.logout_rounded,
                                            size: 17,
                                            color: Color(0xFFF59E0B)),
                                        const SizedBox(width: 6),
                                        const Expanded(
                                          child: Text(
                                            'Salida (Refrigerio / Fin)',
                                            style: TextStyle(
                                                fontWeight: FontWeight.bold,
                                                fontSize: 13.5),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (enableCheckOut) ...[
                                    const SizedBox(height: 10),
                                    InkWell(
                                      borderRadius: BorderRadius.circular(10),
                                      onTap: () async {
                                        final picked =
                                            await ModernTimePickerDialog.show(
                                          context: context,
                                          initialTime: outTime,
                                          title: 'Hora de Salida',
                                          subtitle:
                                              'Salida de ${journey.userName ?? "colaborador"}',
                                          primaryColor:
                                              const Color(0xFFF59E0B),
                                        );
                                        if (picked != null) {
                                          setDialogState(
                                              () => outTime = picked);
                                        }
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 14, vertical: 10),
                                        decoration: BoxDecoration(
                                          color: isDark
                                              ? const Color(0xFF0F172A)
                                              : Colors.white,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                              color: const Color(0xFFF59E0B)
                                                  .withValues(alpha: 0.35)),
                                        ),
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Row(
                                              children: [
                                                const Icon(
                                                    Icons.access_time_rounded,
                                                    size: 18,
                                                    color: Color(0xFFF59E0B)),
                                                const SizedBox(width: 8),
                                                Text(
                                                  formatTimeOfDay(outTime),
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 15,
                                                    letterSpacing: 0.3,
                                                  ),
                                                ),
                                              ],
                                            ),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 3),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFF59E0B)
                                                    .withValues(alpha: 0.15),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: const Text(
                                                'Cambiar',
                                                style: TextStyle(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.bold,
                                                  color: Color(0xFFF59E0B),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
                      decoration: BoxDecoration(
                        color: surfaceBg,
                        border: Border(
                            top: BorderSide(color: borderCol, width: 0.8)),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: isSubmitting
                                      ? null
                                      : () => Navigator.of(ctx).pop(),
                                  style: OutlinedButton.styleFrom(
                                    side: BorderSide(color: borderCol),
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(12)),
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 12),
                                  ),
                                  child: Text(
                                    'Cancelar',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: isDark
                                          ? Colors.grey[300]
                                          : Colors.grey[700],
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
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(12)),
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 12),
                                    elevation: 0,
                                  ),
                                  icon: isSubmitting
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                              color: Colors.white,
                                              strokeWidth: 2),
                                        )
                                      : const Icon(Icons.save_rounded,
                                          size: 18),
                                  label: const Text(
                                    'Guardar Corrección',
                                    style:
                                        TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                  onPressed: isSubmitting
                                      ? null
                                      : () async {
                                          if (!enableCheckIn &&
                                              !enableCheckOut) {
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(
                                              const SnackBar(
                                                  content: Text(
                                                      'Debes habilitar al menos la Entrada o la Salida.')),
                                            );
                                            return;
                                          }

                                          setDialogState(
                                              () => isSubmitting = true);
                                          final scaffoldMessenger =
                                              ScaffoldMessenger.of(context);
                                          final nav = Navigator.of(ctx);

                                          final inStr = enableCheckIn
                                              ? '${inTime.hour.toString().padLeft(2, '0')}:${inTime.minute.toString().padLeft(2, '0')}'
                                              : null;
                                          final outStr = enableCheckOut
                                              ? '${outTime.hour.toString().padLeft(2, '0')}:${outTime.minute.toString().padLeft(2, '0')}'
                                              : null;

                                          try {
                                            final res = await AttendanceService
                                                .correctJourney(
                                              userId: journey.userId,
                                              workDate: journey.workDate,
                                              shift: journey.shift,
                                              checkInTime: inStr,
                                              checkInStatus: inStatus,
                                              checkOutTime: outStr,
                                            );
                                            nav.pop();
                                            scaffoldMessenger.showSnackBar(
                                              SnackBar(
                                                backgroundColor: Colors.green,
                                                content: Text(res['message']
                                                        ?.toString() ??
                                                    'Horarios corregidos exitosamente.'),
                                              ),
                                            );
                                            if (mounted) {
                                              _loadAllRecords();
                                              _loadMyRecords();
                                            }
                                          } catch (e) {
                                            setDialogState(
                                                () => isSubmitting = false);
                                            scaffoldMessenger.showSnackBar(
                                              SnackBar(
                                                backgroundColor: Colors.red,
                                                content: Text(
                                                    'Error al corregir horarios: $e'),
                                              ),
                                            );
                                          }
                                        },
                                ),
                              ),
                            ],
                          ),
                          if (journey.checkIn != null ||
                              journey.checkOut != null) ...[
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: TextButton.icon(
                                style: TextButton.styleFrom(
                                  foregroundColor: const Color(0xFFEF4444),
                                  visualDensity: VisualDensity.compact,
                                ),
                                icon: const Icon(Icons.delete_outline_rounded,
                                    size: 16),
                                label: const Text(
                                  'Eliminar Marca de Asistencia',
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600),
                                ),
                                onPressed: isSubmitting
                                    ? null
                                    : () async {
                                        final scaffoldMessenger =
                                            ScaffoldMessenger.of(context);
                                        final nav = Navigator.of(ctx);

                                        final confirmDelete =
                                            await showDialog<bool>(
                                          context: context,
                                          builder: (deleteCtx) => AlertDialog(
                                            title: const Text(
                                                '¿Eliminar Asistencia?'),
                                            content: Text(
                                              '¿Deseas eliminar este registro de asistencia de ${journey.userName} correspondiente al turno ${journey.shift == AttendanceShift.MORNING ? "Mañana" : "Tarde"} del ${journey.workDate}?',
                                            ),
                                            actions: [
                                              TextButton(
                                                onPressed: () =>
                                                    Navigator.of(deleteCtx)
                                                        .pop(false),
                                                child: const Text('Cancelar'),
                                              ),
                                              ElevatedButton(
                                                style: ElevatedButton.styleFrom(
                                                    backgroundColor:
                                                        const Color(
                                                            0xFFEF4444)),
                                                onPressed: () =>
                                                    Navigator.of(deleteCtx)
                                                        .pop(true),
                                                child: const Text(
                                                    'Sí, Eliminar',
                                                    style: TextStyle(
                                                        color: Colors.white)),
                                              ),
                                            ],
                                          ),
                                        );

                                        if (confirmDelete == true) {
                                          setDialogState(
                                              () => isSubmitting = true);

                                          try {
                                            if (journey.checkIn != null) {
                                              await AttendanceService
                                                  .deleteAttendanceRecord(
                                                      journey.checkIn!.id);
                                            }
                                            if (journey.checkOut != null &&
                                                journey.checkOut?.id !=
                                                    journey.checkIn?.id) {
                                              await AttendanceService
                                                  .deleteAttendanceRecord(
                                                      journey.checkOut!.id);
                                            }
                                            nav.pop();
                                            scaffoldMessenger.showSnackBar(
                                              const SnackBar(
                                                backgroundColor: Colors.green,
                                                content: Text(
                                                    'Registro de asistencia eliminado exitosamente.'),
                                              ),
                                            );
                                            if (mounted) {
                                              _loadAllRecords();
                                              _loadMyRecords();
                                            }
                                          } catch (e) {
                                            setDialogState(
                                                () => isSubmitting = false);
                                            scaffoldMessenger.showSnackBar(
                                              SnackBar(
                                                backgroundColor: Colors.red,
                                                content: Text(
                                                    'Error al eliminar registro: $e'),
                                              ),
                                            );
                                          }
                                        }
                                      },
                              ),
                            ),
                          ],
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

  // --- HELPERS DE FORMATO Y CÁLCULOS PARA EL NUEVO DISEÑO ---

  static const List<String> _monthNames = [
    'Enero',
    'Febrero',
    'Marzo',
    'Abril',
    'Mayo',
    'Junio',
    'Julio',
    'Agosto',
    'Septiembre',
    'Octubre',
    'Noviembre',
    'Diciembre',
  ];

  static const List<String> _shortMonths = [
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

  static const List<String> _shortWeekdays = [
    'Lun',
    'Mar',
    'Mié',
    'Jue',
    'Vie',
    'Sáb',
    'Dom',
  ];

  DateTime? _parseWorkDate(ShiftJourneyRecord journey) {
    final ts = journey.checkIn?.timestamp ?? journey.checkOut?.timestamp;
    if (ts != null) return ts;
    try {
      final parts = journey.workDate.split('-');
      if (parts.length == 3) {
        return DateTime(
            int.parse(parts[0]), int.parse(parts[1]), int.parse(parts[2]));
      }
    } catch (_) {}
    return null;
  }

  String _formatShortDate(ShiftJourneyRecord journey) {
    final dt = _parseWorkDate(journey);
    if (dt == null) return journey.workDate;
    final weekday = _shortWeekdays[dt.weekday - 1];
    final month = _shortMonths[dt.month - 1];
    return '$weekday, ${dt.day} $month';
  }

  String _format24Hour(DateTime? dt) {
    if (dt == null) return '--:--';
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  Widget _buildSupervisorHistory(UserModel user) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : const Color(0xFF102027);
    final muted = isDark ? const Color(0xFFB7C4C8) : const Color(0xFF334155);
    final teal = const Color(0xFF005653);
    final journeys = ShiftJourneyRecord.groupFromRecords(_allRecords);
    final mine = journeys.where((j) => j.userId == user.id).toList();
    final scoped = switch (_selectedSupervisorScope) {
      'Mías' => mine,
      'Equipo' => journeys.where((j) => j.userId != user.id).toList(),
      _ => journeys,
    };
    final currentYear = DateTime.now().year;
    const firstHistoryYear = 2026;
    final years = <int>{
      for (var year = firstHistoryYear; year <= currentYear; year++) year,
    };
    if (years.isEmpty) years.add(currentYear);
    final sortedYears = years.toList()..sort((a, b) => b.compareTo(a));
    if (!years.contains(_selectedHistoryYear)) _selectedHistoryYear = currentYear;
    final yearJourneys = scoped.where((j) => _parseWorkDate(j)?.year == _selectedHistoryYear).toList();
    final sortedMonths = List<int>.generate(12, (index) => 12 - index);
    final filtered = yearJourneys.where((j) {
      final date = _parseWorkDate(j);
      if (date == null) return false;
      if (_selectedHistoryMonth != null && date.month != _selectedHistoryMonth) return false;
      final query = _searchQuery.trim().toLowerCase();
      if (query.isEmpty) return true;
      return (j.userName ?? '').toLowerCase().contains(query) ||
          (j.userDocument ?? '').toLowerCase().contains(query) ||
          (j.userEmail ?? '').toLowerCase().contains(query) ||
          j.workDate.toLowerCase().contains(query);
    }).toList();
    final monthGroups = <int, List<ShiftJourneyRecord>>{};
    for (final journey in filtered) {
      final month = _parseWorkDate(journey)?.month;
      if (month != null) monthGroups.putIfAbsent(month, () => []).add(journey);
    }
    final sortedGroupMonths = monthGroups.keys.toList()..sort((a, b) => b.compareTo(a));

    return Scaffold(
      backgroundColor: WallpaperService.currentWallpaper.hasWallpaper
          ? Colors.transparent
          : ThemeService.scaffoldBg(context),
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _loadAllRecords,
          color: teal,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              Row(children: [
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: Icon(Icons.arrow_back_rounded, color: ink),
                  style: IconButton.styleFrom(backgroundColor: _innerBoxBg(context), fixedSize: const Size(40, 40)),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text('Historial de\nasistencias', style: TextStyle(color: ink, fontSize: 18, height: 1.1, fontWeight: FontWeight.w700))),
                IconButton(
                  tooltip: 'Generar PDF de asistencias',
                  onPressed: _isGeneratingPdf ? null : () => _exportSupervisorPdfReport(user),
                  icon: _isGeneratingPdf
                      ? const SizedBox(width: 19, height: 19, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.picture_as_pdf_rounded),
                  color: teal,
                ),
              ]),
              const SizedBox(height: 22),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: _innerBoxBg(context), border: Border.all(color: _cardBorder(context)), borderRadius: BorderRadius.circular(19)),
                child: Row(children: [
                  Container(width: 38, height: 38, decoration: BoxDecoration(color: _cardBg(context), shape: BoxShape.circle), child: Icon(Icons.inventory_2_outlined, size: 19, color: teal)),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Archivo histórico activo', style: TextStyle(color: ink, fontSize: 13, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 5),
                    Text('Tus asistencias y las de todo el equipo se conservan de forma permanente.', style: TextStyle(color: muted, fontSize: 11, height: 1.3)),
                  ])),
                  const SizedBox(width: 8),
                  Text(
                    _allRecordsServerConfirmed
                        ? '${_allRecords.length} reg.'
                        : (_isLoadingAll ? '...' : 'Sin conexión'),
                    style: TextStyle(color: teal, fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ]),
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(color: _innerBoxBg(context), border: Border.all(color: _cardBorder(context)), borderRadius: BorderRadius.circular(24)),
                child: Row(children: ['Todo', 'Mías', 'Equipo'].map((tab) {
                  final selected = _selectedSupervisorScope == tab;
                  return Expanded(child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => setState(() { _selectedSupervisorScope = tab; _selectedHistoryMonth = null; }),
                    child: AnimatedContainer(duration: const Duration(milliseconds: 150), padding: const EdgeInsets.symmetric(vertical: 10), decoration: BoxDecoration(color: selected ? teal : Colors.transparent, borderRadius: BorderRadius.circular(20)), child: Text(tab, textAlign: TextAlign.center, style: TextStyle(color: selected ? Colors.white : ink, fontSize: 12, fontWeight: FontWeight.w600))),
                  ));
                }).toList()),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _searchController,
                onChanged: (value) => setState(() => _searchQuery = value),
                style: TextStyle(color: ink, fontSize: 12),
                decoration: InputDecoration(
                  hintText: 'Buscar por colaborador o fecha...',
                  hintStyle: TextStyle(color: muted.withValues(alpha: .75), fontSize: 12),
                  prefixIcon: Icon(Icons.search_rounded, size: 18, color: muted),
                  isDense: true,
                  filled: true,
                  fillColor: _cardBg(context),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide(color: _cardBorder(context))),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide(color: teal, width: 1.3)),
                  suffixIcon: _searchQuery.isEmpty ? null : IconButton(icon: const Icon(Icons.close_rounded, size: 16), onPressed: () { _searchController.clear(); setState(() => _searchQuery = ''); }),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                ...sortedYears.map((year) => _historyFilterChip('Todo $year', _selectedHistoryYear == year && _selectedHistoryMonth == null, () => setState(() { _selectedHistoryYear = year; _selectedHistoryMonth = null; }), teal, ink)),
                ...sortedMonths.map((month) => _historyFilterChip(_monthNames[month - 1], _selectedHistoryMonth == month, () => setState(() { _selectedHistoryMonth = month; }), teal, ink)),
              ]),
              const SizedBox(height: 18),
              if (_isLoadingAll && _allRecords.isEmpty)
                const Padding(padding: EdgeInsets.all(36), child: Center(child: CircularProgressIndicator()))
              else if (filtered.isEmpty)
                Container(padding: const EdgeInsets.all(24), decoration: BoxDecoration(color: _cardBg(context), border: Border.all(color: _cardBorder(context)), borderRadius: BorderRadius.circular(18)), child: Text('No hay asistencias para mostrar con estos filtros.', textAlign: TextAlign.center, style: TextStyle(color: muted, fontSize: 13)))
              else
                ...sortedGroupMonths.expand((month) => [
                  Padding(padding: const EdgeInsets.only(bottom: 8, top: 2), child: Row(children: [Expanded(child: Text('${_monthNames[month - 1]} $_selectedHistoryYear', style: TextStyle(color: ink, fontSize: 14, fontWeight: FontWeight.w700))), Text(month == DateTime.now().month && _selectedHistoryYear == DateTime.now().year ? 'Recientes' : 'Histórico', style: TextStyle(color: muted, fontSize: 10))])),
                  ...monthGroups[month]!.map((journey) => _buildSupervisorHistoryCard(journey, user)),
                  const SizedBox(height: 10),
                ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _historyFilterChip(String label, bool selected, VoidCallback onTap, Color teal, Color ink) => InkWell(
    borderRadius: BorderRadius.circular(20),
    onTap: onTap,
    child: Container(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9), decoration: BoxDecoration(color: selected ? teal : _innerBoxBg(context), borderRadius: BorderRadius.circular(20), border: Border.all(color: selected ? teal : _cardBorder(context))), child: Text(label, style: TextStyle(color: selected ? Colors.white : ink, fontSize: 10.5, fontWeight: FontWeight.w500))),
  );

  Widget _buildSupervisorHistoryCard(ShiftJourneyRecord journey, UserModel currentUser) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ink = isDark ? Colors.white : const Color(0xFF102027);
    final muted = isDark ? const Color(0xFFB7C4C8) : const Color(0xFF334155);
    final isMe = journey.userId == currentUser.id;
    final name = isMe ? '${journey.userName ?? currentUser.fullName} (Tú)' : (journey.userName ?? 'Colaborador');
    final initials = name.trim().split(RegExp(r'\s+')).where((part) => part.isNotEmpty).take(2).map((part) => part[0].toUpperCase()).join();
    final late = (journey.checkIn ?? journey.checkOut)?.status == AttendanceStatus.LATE;
    final statusLabel = journey.checkIn == null ? 'Pendiente' : (late ? 'Tardanza' : 'A tiempo');
    final statusColor = journey.checkIn == null ? const Color(0xFFFDE68A) : (late ? const Color(0xFFFFD1C8) : const Color(0xFFC9F2DF));
    final inTime = _format24Hour(journey.checkIn?.timestamp);
    final outTime = _format24Hour(journey.checkOut?.timestamp);
    final duration = journey.checkIn != null && journey.checkOut != null
        ? journey.checkOut!.timestamp.difference(journey.checkIn!.timestamp)
        : null;
    final durationLabel = duration == null ? 'Pendiente' : '${duration.inHours}h ${(duration.inMinutes % 60).toString().padLeft(2, '0')}m';
    final date = _parseWorkDate(journey);
    final dateLabel = date == null ? journey.workDate : '${date.day} ${_shortMonths[date.month - 1]} ${date.year}';
    final subtitle = '${journey.shift == AttendanceShift.MORNING ? 'Turno Mañana' : 'Turno Tarde'} · $dateLabel';
    final border = _cardBorder(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 10),
      decoration: BoxDecoration(color: _cardBg(context), borderRadius: BorderRadius.circular(18), border: Border.all(color: isMe ? const Color(0xFF00635F) : border, width: isMe ? 1.1 : 1)),
      child: Column(children: [
        Row(children: [
          Container(width: 36, height: 36, alignment: Alignment.center, decoration: BoxDecoration(color: isMe ? const Color(0xFF005653) : _innerBoxBg(context), shape: BoxShape.circle), child: Text(initials.isEmpty ? '?' : initials, style: TextStyle(color: isMe ? Colors.white : muted, fontSize: 10, fontWeight: FontWeight.w700))),
          const SizedBox(width: 9),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontSize: 12, fontWeight: FontWeight.w700)), const SizedBox(height: 2), Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: muted, fontSize: 10))])),
          const SizedBox(width: 6),
          Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5), decoration: BoxDecoration(color: statusColor, borderRadius: BorderRadius.circular(16)), child: Text(statusLabel, style: TextStyle(color: late ? const Color(0xFF9A3412) : const Color(0xFF075E46), fontSize: 9, fontWeight: FontWeight.w600))),
        ]),
        const SizedBox(height: 9),
        Divider(height: 1, color: border),
        const SizedBox(height: 7),
        Row(children: [Expanded(child: Text('Entrada  $inTime', style: TextStyle(color: ink, fontSize: 10.5, fontFeatures: const [FontFeature.tabularFigures()]))), Expanded(child: Text('Salida  $outTime', textAlign: TextAlign.center, style: TextStyle(color: ink, fontSize: 10.5, fontFeatures: const [FontFeature.tabularFigures()]))), Text(durationLabel, style: TextStyle(color: muted, fontSize: 10, fontFeatures: const [FontFeature.tabularFigures()]))]),
      ]),
    );
  }

  void _showMonthPickerDialog(List<ShiftJourneyRecord> journeys) {
    // Obtener meses disponibles desde los registros + mes actual
    final monthsSet = <DateTime>{
      DateTime(DateTime.now().year, DateTime.now().month),
      _selectedMonth,
    };
    for (final j in journeys) {
      final dt = _parseWorkDate(j);
      if (dt != null) {
        monthsSet.add(DateTime(dt.year, dt.month));
      }
    }
    final availableMonths = monthsSet.toList()
      ..sort((a, b) => b.compareTo(a));

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = ThemeService.primaryColor(context);

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF101A1D) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            border: Border.all(color: _cardBorder(ctx)),
          ),
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Text(
                'Seleccionar mes',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 12),
              ...availableMonths.map((month) {
                final isSelected = month.year == _selectedMonth.year &&
                    month.month == _selectedMonth.month;
                final label =
                    '${_monthNames[month.month - 1]} ${month.year}';
                return ListTile(
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                  leading: Icon(
                    Icons.calendar_month_rounded,
                    color: isSelected
                        ? primary
                        : (isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B)),
                  ),
                  title: Text(
                    label,
                    style: TextStyle(
                      fontWeight:
                          isSelected ? FontWeight.w700 : FontWeight.w500,
                      color: isSelected
                          ? primary
                          : (isDark ? Colors.white : const Color(0xFF0F172A)),
                    ),
                  ),
                  trailing: isSelected
                      ? Icon(Icons.check_circle_rounded, color: primary)
                      : null,
                  onTap: () {
                    setState(() => _selectedMonth = month);
                    Navigator.pop(ctx);
                  },
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopUserHeader(
      BuildContext context, UserModel? user, Color primaryColor) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const darkSlate = Color(0xFF0F172A);
    final name = user?.fullName ?? 'Colaborador';
    final position = user?.position?.isNotEmpty == true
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
                SizedBox(
                  height: 20,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      name,
                      maxLines: 1,
                      style: TextStyle(
                        color: isDark ? Colors.white : darkSlate,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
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
          ValueListenableBuilder<bool>(
            valueListenable: ConnectivityService.isOnlineNotifier,
            builder: (context, online, _) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
              decoration: BoxDecoration(
                color: online
                    ? const Color(0xFFD2F3E2)
                    : const Color(0xFFFCE2E2),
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
                    online ? 'En línea' : 'Offline',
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
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCleanJourneyItem(
    BuildContext context,
    ShiftJourneyRecord journey, {
    required bool showUserName,
    required bool canEdit,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = ThemeService.primaryColor(context);
    const darkSlate = Color(0xFF0F172A);

   final isLate = journey.checkIn?.status == AttendanceStatus.LATE;
    final isRegistered = journey.checkIn != null &&
        journey.checkIn!.status != AttendanceStatus.ON_TIME &&
        !isLate;
    final hasCheckIn = journey.checkIn != null;

    // Badge derecho de estado (igual al mockup)
    late final String statusText;
    late final Color statusBg;
    late final Color statusFg;
    late final Color dotColor;

    if (!hasCheckIn) {
      statusText = 'Sin entrada';
      statusBg = isDark
          ? const Color(0xFF334155).withValues(alpha: 0.45)
          : const Color(0xFFF1F5F9);
      statusFg = isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);
      dotColor = statusFg;
    } else if (isLate) {
      statusText = 'Tardanza';
      statusBg = isDark
          ? const Color(0xFF7F1D1D).withValues(alpha: 0.42)
          : const Color(0xFFFEE2E2);
      statusFg = isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C);
      dotColor = isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
    } else if (isRegistered) {
      statusText = 'Registrada';
      statusBg = primaryColor.withValues(alpha: isDark ? 0.22 : 0.14);
      statusFg = primaryColor;
      dotColor = primaryColor;
    } else {
      statusText = 'A tiempo';
      statusBg = isDark
          ? const Color(0xFF064E3B).withValues(alpha: 0.55)
          : const Color(0xFFD1FAE5);
      statusFg = isDark ? const Color(0xFF6EE7B7) : const Color(0xFF047857);
      dotColor = isDark ? const Color(0xFF34D399) : const Color(0xFF10B981);
    }

    final inStr = _format24Hour(journey.checkIn?.timestamp);
    final outStr = _format24Hour(journey.checkOut?.timestamp);
    final shiftLabel =
        journey.shift == AttendanceShift.MORNING ? 'Mañana' : 'Tarde';

    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: canEdit ? () => _showEditJourneyDialog(journey) : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: _cardBg(context),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _cardBorder(context), width: 1.1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (showUserName &&
                    journey.userName != null &&
                    journey.userName!.isNotEmpty) ...[
                  Row(
                    children: [
                      Icon(Icons.person_outline_rounded,
                          size: 13.5, color: primaryColor),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          journey.userName!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: primaryColor,
                          ),
                        ),
                      ),
                      if (canEdit)
                        Icon(
                          Icons.edit_outlined,
                          size: 14,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      _formatShortDate(journey),
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white : darkSlate,
                        letterSpacing: -0.2,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: statusBg,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: dotColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            statusText,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: statusFg,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '$inStr - $outStr',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: isDark
                            ? const Color(0xFFCBD5E1)
                            : const Color(0xFF334155),
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          journey.shift == AttendanceShift.MORNING
                              ? Icons.wb_sunny_outlined
                              : Icons.nights_stay_outlined,
                          size: 14,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Sede Central · $shiftLabel',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B),
                          ),
                        ),
                      ],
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

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
        ThemeService.themeModeNotifier,
        ThemeService.accentColorNotifier,
        WallpaperService.wallpaperNotifier,
      ]),
      builder: (context, _) {
        final hasWallpaper = WallpaperService.currentWallpaper.hasWallpaper;

        return ValueListenableBuilder<UserModel?>(
          valueListenable: StorageService.currentUserNotifier,
          builder: (context, user, _) {
            final isAdmin = user != null && user.isAdmin;
            final isSupervisor = user != null && user.isSupervisor;
            final canManageAttendance = user?.canManageAttendanceQr == true;
            final canEditAttendance = user?.canEditAttendance == true;

            if (isSupervisor && user != null) {
              if (_allRecords.isEmpty && !_isLoadingAll && !_hasFetchedAll) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _loadAllRecords();
                });
              }
              return _buildSupervisorHistory(user);
            }

            if (canManageAttendance) {
              if (_allRecords.isEmpty && !_isLoadingAll && !_hasFetchedAll) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) {
                    _loadAllRecords();
                  }
                });
              }

              return Scaffold(
                backgroundColor: hasWallpaper
                    ? Colors.transparent
                    : ThemeService.scaffoldBg(context),
                body: _buildJourneyList(
                  ShiftJourneyRecord.groupFromRecords(_allRecords),
                  _isLoadingAll,
                  _loadAllRecords,
                  user: user,
                  titleText: isAdmin ? 'Control General' : 'Historial',
                  showUserName: true,
                  canEdit: canEditAttendance,
                  showAdminActions: true,
                ),
              );
            }

            if (!_hasFetchedMy && !_isLoadingMy) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _loadMyRecords();
              });
            }

            return Scaffold(
              backgroundColor: hasWallpaper
                  ? Colors.transparent
                  : ThemeService.scaffoldBg(context),
              body: _buildJourneyList(
                ShiftJourneyRecord.groupFromRecords(_myRecords),
                _isLoadingMy,
                _loadMyRecords,
                user: user,
                titleText: 'Historial',
                showUserName: false,
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildJourneyList(
    List<ShiftJourneyRecord> journeys,
    bool isLoading,
    Future<void> Function() onRefresh, {
    required UserModel? user,
    required String titleText,
    required bool showUserName,
    bool canEdit = false,
    bool showAdminActions = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = ThemeService.primaryColor(context);
    const darkSlate = Color(0xFF0F172A);

    // 1. Filtrar por mes seleccionado (si existen registros en ese mes; si el usuario
    //    tiene historial en otros meses y aún no cambió el selector, mostrar todos si el mes actual está vacío)
    final monthJourneys = journeys.where((j) {
      final dt = _parseWorkDate(j);
      if (dt == null) return true;
      return dt.year == _selectedMonth.year && dt.month == _selectedMonth.month;
    }).toList();

    final baseForStats =
        monthJourneys.isNotEmpty ? monthJourneys : journeys;

    // 2. Cálculo real de KPIs (Días asistidos y Puntualidad)
    final uniqueDays = <String>{};
    int validCheckIns = 0;
    int onTimeCount = 0;

    for (final j in baseForStats) {
      if (j.checkIn != null || j.checkOut != null) {
        uniqueDays.add(j.workDate);
      }
      if (j.checkIn != null) {
        validCheckIns++;
        if (j.checkIn!.status != AttendanceStatus.LATE) {
          onTimeCount++;
        }
      }
    }

    final attendedDaysCount = uniqueDays.length;
    final punctualityPct = validCheckIns == 0
        ? 100
        : ((onTimeCount / validCheckIns) * 100).round();

    // 3. Filtrar por píldora seleccionada (Todos / Mañana / Tarde) y búsqueda
    final activeSearch = showUserName ? _searchQuery : '';
    final query = activeSearch.trim().toLowerCase();

    final filtered = baseForStats.where((journey) {
      if (_selectedShiftFilter == 'Mañana' &&
          journey.shift != AttendanceShift.MORNING) {
        return false;
      }
      if (_selectedShiftFilter == 'Tarde' &&
          journey.shift != AttendanceShift.AFTERNOON) {
        return false;
      }
      if (query.isEmpty) return true;
      return (journey.userName ?? '').toLowerCase().contains(query) ||
          (journey.userDocument ?? '').toLowerCase().contains(query) ||
          (journey.userEmail ?? '').toLowerCase().contains(query) ||
          journey.workDate.toLowerCase().contains(query);
    }).toList();

    final currentMonthLabel =
        '${_monthNames[_selectedMonth.month - 1]} ${_selectedMonth.year}';
    const filterTabs = ['Todos', 'Mañana', 'Tarde'];

    return SafeArea(
      top: true,
      bottom: false,
      child: RefreshIndicator(
        onRefresh: onRefresh,
        color: primaryColor,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Responsive.constrained(
            context,
            maxTabletWidth: 720,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. HEADER SUPERIOR DE USUARIO (Igual que Perfil y Mockup)
                _buildTopUserHeader(context, user, primaryColor),

                // 2. TÍTULO "Historial" + SELECTOR DE MES + ACCIONES ADMIN
                Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          titleText,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                            color: isDark ? Colors.white : darkSlate,
                          ),
                        ),
                      ),
                      if (showAdminActions) ...[
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: Icon(Icons.person_add_alt_1_rounded,
                              size: 20, color: primaryColor),
                          tooltip: 'Marcación Manual',
                          onPressed: _showManualAttendanceDialog,
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: _isGeneratingPdf
                              ? SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: primaryColor),
                                )
                              : Icon(Icons.picture_as_pdf_rounded,
                                  size: 20, color: primaryColor),
                          tooltip: 'Exportar PDF',
                          onPressed: _isGeneratingPdf ? null : _exportPdfReport,
                        ),
                        const SizedBox(width: 4),
                      ],
                      InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => _showMonthPickerDialog(journeys),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 7),
                          decoration: BoxDecoration(
                            color: _cardBg(context),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: _cardBorder(context)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.calendar_today_outlined,
                                  size: 14, color: primaryColor),
                              const SizedBox(width: 6),
                              Text(
                                currentMonthLabel,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: isDark ? Colors.white : darkSlate,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // 3. TARJETAS KPI: DÍAS ASISTIDOS Y PUNTUALIDAD
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: _cardBg(context),
                          borderRadius: BorderRadius.circular(18),
                          border:
                              Border.all(color: _cardBorder(context), width: 1.1),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Días asistidos',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF64748B),
                                  ),
                                ),
                                Icon(Icons.event_available_outlined,
                                    size: 17, color: primaryColor),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '$attendedDaysCount',
                              style: TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w800,
                                color: isDark ? Colors.white : darkSlate,
                                height: 1.1,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: _cardBg(context),
                          borderRadius: BorderRadius.circular(18),
                          border:
                              Border.all(color: _cardBorder(context), width: 1.1),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Puntualidad',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                    color: isDark
                                        ? const Color(0xFF94A3B8)
                                        : const Color(0xFF64748B),
                                  ),
                                ),
                                Icon(Icons.schedule_rounded,
                                    size: 17, color: primaryColor),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '$punctualityPct%',
                              style: TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w800,
                                color: isDark ? Colors.white : darkSlate,
                                height: 1.1,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                // 4. PÍLDORAS DE FILTRO (Todos / Mañana / Tarde)
                Row(
                  children: filterTabs.map((tab) {
                    final selected = _selectedShiftFilter == tab;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () =>
                            setState(() => _selectedShiftFilter = tab),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 8),
                          decoration: BoxDecoration(
                            color: selected ? primaryColor : _innerBoxBg(context),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: selected
                                  ? primaryColor
                                  : _cardBorder(context).withValues(alpha: 0.5),
                            ),
                          ),
                          child: Text(
                            tab,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight:
                                  selected ? FontWeight.w700 : FontWeight.w500,
                              color: selected
                                  ? (primaryColor.computeLuminance() > 0.52
                                      ? const Color(0xFF102027)
                                      : Colors.white)
                                  : (isDark
                                      ? const Color(0xFFCBD5E1)
                                      : const Color(0xFF334155)),
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),

                // Buscador para administradores / supervisores
                if (showUserName) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _searchController,
                    onChanged: (val) => setState(() => _searchQuery = val),
                    decoration: InputDecoration(
                      hintText: 'Buscar por colaborador, DNI o fecha...',
                      hintStyle: TextStyle(
                        fontSize: 12,
                        color: isDark
                            ? const Color(0xFF64748B)
                            : const Color(0xFF94A3B8),
                      ),
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 16),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                            )
                          : null,
                      filled: true,
                      fillColor: _innerBoxBg(context),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 10),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide:
                            BorderSide(color: _cardBorder(context), width: 1.1),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(
                          color: _cardBorder(context).withValues(alpha: 0.6),
                          width: 1.1,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide:
                            BorderSide(color: primaryColor, width: 1.4),
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 14),

                // 5. LISTA DE JORNADAS CON DISEÑO MINIMALISTA
                if (isLoading)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: Center(
                      child: SizedBox(
                        width: 30,
                        height: 30,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.6,
                          valueColor:
                              AlwaysStoppedAnimation<Color>(primaryColor),
                        ),
                      ),
                    ),
                  )
                else if (filtered.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: _cardBg(context),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: _cardBorder(context)),
                    ),
                    child: Column(
                      children: [
                        Icon(
                          Icons.event_busy_outlined,
                          size: 36,
                          color: primaryColor,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Sin registros para mostrar',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14.5,
                            color: isDark ? Colors.white : darkSlate,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'No se encontraron asistencias en el filtro o mes seleccionado.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  ...filtered.map(
                    (journey) => _buildCleanJourneyItem(
                      context,
                      journey,
                      showUserName: showUserName,
                      canEdit: canEdit,
                    ),
                  ),

                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
