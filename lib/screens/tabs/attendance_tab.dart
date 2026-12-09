import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../utils/responsive.dart';
import '../../models/attendance_model.dart';
import '../../models/user_model.dart';
import '../../services/storage_service.dart';
import '../../services/attendance_service.dart';
import '../../services/pdf_report_service.dart';
import '../../widgets/shift_journey_card.dart';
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
  bool _hasFetchedMy = false;
  bool _isGeneratingPdf = false;

  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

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

    final user = StorageService.currentUserNotifier.value ?? StorageService.currentUser;
    final canManage = user != null && (user.isAdmin || user.isSupervisor || user.canManageAttendanceQr);
    if (canManage) {
      _loadAllRecords();
      _loadMyRecords();
    } else {
      _loadMyRecords();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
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
    if (_allRecords.isEmpty) {
      setState(() => _isLoadingAll = true);
    }
    try {
      final records = await AttendanceService.getAllRecords();
      if (mounted) {
        setState(() {
          _allRecords = records;
          _isLoadingAll = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoadingAll = false;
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
      await PdfReportService.generateAndPreviewReport(
        records: _allRecords,
        currentUser: user,
      );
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

  Future<void> _showManualAttendanceDialog() async {
    final primary = ThemeService.primaryColor(context);
    final dniController = TextEditingController();
    AttendanceType selectedType = AttendanceType.CHECK_IN;
    AttendanceShift selectedShift =
        DateTime.now().hour < 13 ? AttendanceShift.MORNING : AttendanceShift.AFTERNOON;
    bool isSubmitting = false;

    await showDialog(
      context: context,
      barrierDismissible: true,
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
                    // Header con degradado ámbar de contingencia
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
                      decoration: BoxDecoration(
                        color: primary.withValues(alpha: isDark ? 0.12 : 0.08),
                        border: Border(bottom: BorderSide(color: borderCol, width: 0.8)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: primary.withValues(alpha: isDark ? 0.25 : 0.15),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: primary.withValues(alpha: 0.35),
                                width: 1,
                              ),
                            ),
                            child: Icon(Icons.assignment_ind_rounded, color: primary, size: 22),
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

                    // Contenido Scrolleable Seguro
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Campo DNI del Colaborador
                            const Text(
                              'DNI del Colaborador *',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: dniController,
                              keyboardType: TextInputType.number,
                              maxLength: 8,
                              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                              onChanged: (_) => setDialogState(() {}),
                              decoration: InputDecoration(
                                hintText: 'Ingrese los 8 dígitos del DNI',
                                hintStyle: TextStyle(
                                  fontSize: 12.5,
                                  color: isDark ? Colors.grey[500] : Colors.grey[400],
                                ),
                                prefixIcon: const Icon(Icons.badge_outlined, size: 20),
                                suffixIcon: dniController.text.trim().length == 8
                                    ? const Icon(Icons.check_circle_rounded, color: Color(0xFF10B981), size: 20)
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
                                  borderSide: BorderSide(color: primary, width: 1.5),
                                ),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              ),
                            ),

                            const SizedBox(height: 14),

                            // Selector de Turno: MAÑANA / TARDE
                            const Text(
                              'Turno de la Jornada *',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: InkWell(
                                    onTap: () => setDialogState(() => selectedShift = AttendanceShift.MORNING),
                                    borderRadius: BorderRadius.circular(12),
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 150),
                                      padding: const EdgeInsets.symmetric(vertical: 10),
                                      decoration: BoxDecoration(
                                        color: selectedShift == AttendanceShift.MORNING
                                            ? const Color(0xFF3B82F6).withValues(alpha: isDark ? 0.22 : 0.12)
                                            : surfaceBg,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: selectedShift == AttendanceShift.MORNING
                                              ? const Color(0xFF3B82F6)
                                              : borderCol,
                                          width: selectedShift == AttendanceShift.MORNING ? 1.5 : 1,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            Icons.wb_sunny_rounded,
                                            size: 16,
                                            color: selectedShift == AttendanceShift.MORNING
                                                ? const Color(0xFF3B82F6)
                                                : textMuted,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            'MAÑANA',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: selectedShift == AttendanceShift.MORNING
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
                                    onTap: () => setDialogState(() => selectedShift = AttendanceShift.AFTERNOON),
                                    borderRadius: BorderRadius.circular(12),
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 150),
                                      padding: const EdgeInsets.symmetric(vertical: 10),
                                      decoration: BoxDecoration(
                                        color: selectedShift == AttendanceShift.AFTERNOON
                                            ? const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.22 : 0.12)
                                            : surfaceBg,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: selectedShift == AttendanceShift.AFTERNOON
                                              ? const Color(0xFFF59E0B)
                                              : borderCol,
                                          width: selectedShift == AttendanceShift.AFTERNOON ? 1.5 : 1,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            Icons.nights_stay_rounded,
                                            size: 16,
                                            color: selectedShift == AttendanceShift.AFTERNOON
                                                ? const Color(0xFFF59E0B)
                                                : textMuted,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            'TARDE',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: selectedShift == AttendanceShift.AFTERNOON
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

                            // Selector de Tipo: ENTRADA / SALIDA
                            const Text(
                              'Tipo de Marcación *',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: InkWell(
                                    onTap: () => setDialogState(() => selectedType = AttendanceType.CHECK_IN),
                                    borderRadius: BorderRadius.circular(12),
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 150),
                                      padding: const EdgeInsets.symmetric(vertical: 10),
                                      decoration: BoxDecoration(
                                        color: selectedType == AttendanceType.CHECK_IN
                                            ? const Color(0xFF10B981).withValues(alpha: isDark ? 0.22 : 0.12)
                                            : surfaceBg,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: selectedType == AttendanceType.CHECK_IN
                                              ? const Color(0xFF10B981)
                                              : borderCol,
                                          width: selectedType == AttendanceType.CHECK_IN ? 1.5 : 1,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            Icons.login_rounded,
                                            size: 17,
                                            color: selectedType == AttendanceType.CHECK_IN
                                                ? const Color(0xFF10B981)
                                                : textMuted,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            'ENTRADA',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: selectedType == AttendanceType.CHECK_IN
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
                                    onTap: () => setDialogState(() => selectedType = AttendanceType.CHECK_OUT),
                                    borderRadius: BorderRadius.circular(12),
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 150),
                                      padding: const EdgeInsets.symmetric(vertical: 10),
                                      decoration: BoxDecoration(
                                        color: selectedType == AttendanceType.CHECK_OUT
                                            ? const Color(0xFFF97316).withValues(alpha: isDark ? 0.22 : 0.12)
                                            : surfaceBg,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                          color: selectedType == AttendanceType.CHECK_OUT
                                              ? const Color(0xFFF97316)
                                              : borderCol,
                                          width: selectedType == AttendanceType.CHECK_OUT ? 1.5 : 1,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            Icons.logout_rounded,
                                            size: 17,
                                            color: selectedType == AttendanceType.CHECK_OUT
                                                ? const Color(0xFFF97316)
                                                : textMuted,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            'SALIDA',
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: selectedType == AttendanceType.CHECK_OUT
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

                    // Barra Inferior de Acciones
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
                              onPressed: isSubmitting ? null : () => Navigator.of(ctx).pop(),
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
                              icon: isSubmitting
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                    )
                                  : const Icon(Icons.how_to_reg_rounded, size: 18),
                              label: const Text(
                                'Registrar Asistencia',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              onPressed: isSubmitting
                                  ? null
                                  : () async {
                                      final dni = dniController.text.trim();
                                      // Capturar referencias antes de cualquier await
                                      final scaffoldMessenger = ScaffoldMessenger.of(context);
                                      final nav = Navigator.of(ctx);
                                      if (!RegExp(r'^\d{8}$').hasMatch(dni)) {
                                        scaffoldMessenger.showSnackBar(
                                          const SnackBar(content: Text('El DNI debe tener 8 dígitos numéricos.')),
                                        );
                                        return;
                                      }
                                      setDialogState(() => isSubmitting = true);

                                      try {
                                        final res = await AttendanceService.registerManualAttendance(
                                          dni: dni,
                                          type: selectedType.name,
                                          shift: selectedShift.name,
                                          observation: '',
                                        );
                                        nav.pop();
                                        scaffoldMessenger.showSnackBar(
                                          SnackBar(
                                            content: Text(res['message']?.toString() ?? 'Asistencia registrada con éxito.'),
                                            backgroundColor: Colors.green,
                                          ),
                                        );
                                        if (mounted) {
                                          _loadAllRecords();
                                                                _loadMyRecords();
                                        }
                                      } catch (e) {
                                        setDialogState(() => isSubmitting = false);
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

  /// Diálogo para que el Administrador o Supervisor edite los horarios de Entrada y Salida
  /// de cualquier colaborador (soluciona cuando llegan temprano, olvidan marcar entrada y marcan a la 1 PM)
  Future<void> _showEditJourneyDialog(ShiftJourneyRecord journey) async {
    final primary = ThemeService.primaryColor(context);

    final isMorning = journey.shift == AttendanceShift.MORNING;

    // Horas iniciales
    TimeOfDay inTime = journey.checkIn != null
        ? TimeOfDay.fromDateTime(journey.checkIn!.timestamp)
        : TimeOfDay(hour: isMorning ? 8 : 14, minute: 0);

    TimeOfDay outTime = journey.checkOut != null
        ? TimeOfDay.fromDateTime(journey.checkOut!.timestamp)
        : TimeOfDay(hour: isMorning ? 13 : 18, minute: isMorning ? 0 : 30);

    bool enableCheckIn = true;
    bool enableCheckOut = journey.checkOut != null || (journey.checkIn != null && journey.isPendingCheckOut);

    AttendanceStatus inStatus = journey.checkIn?.status ?? AttendanceStatus.ON_TIME;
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
          final surfaceBg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC);
          final borderCol = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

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
                    // Header con degradado sutil
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 16, 12, 16),
                      decoration: BoxDecoration(
                        color: primary.withValues(alpha: isDark ? 0.12 : 0.08),
                        border: Border(bottom: BorderSide(color: borderCol, width: 0.8)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: primary.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(Icons.edit_calendar_rounded, color: primary, size: 22),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Editar Horarios de Asistencia',
                                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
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

                    // Contenido Scrolleable
                    Flexible(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Badges (Fecha, DNI, Turno)
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: surfaceBg,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: borderCol),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.calendar_today_rounded, size: 12, color: Colors.grey),
                                      const SizedBox(width: 5),
                                      Text(
                                        'Fecha: ${journey.workDate}',
                                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                                      ),
                                    ],
                                  ),
                                ),
                                if (journey.userDocument != null && journey.userDocument!.isNotEmpty)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: surfaceBg,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: borderCol),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(Icons.badge_rounded, size: 12, color: Colors.grey),
                                        const SizedBox(width: 5),
                                        Text(
                                          'DNI: ${journey.userDocument}',
                                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                                        ),
                                      ],
                                    ),
                                  ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: isMorning
                                        ? const Color(0xFF2563EB).withValues(alpha: 0.15)
                                        : const Color(0xFFD97706).withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: isMorning
                                          ? const Color(0xFF2563EB).withValues(alpha: 0.4)
                                          : const Color(0xFFD97706).withValues(alpha: 0.4),
                                    ),
                                  ),
                                  child: Text(
                                    journey.shift == AttendanceShift.MORNING ? 'Turno Mañana' : 'Turno Tarde',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: isMorning ? const Color(0xFF3B82F6) : const Color(0xFFF59E0B),
                                    ),
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 14),

                            // 1. SECCIÓN ENTRADA (Tarjeta Verde Esmeralda)
                            Container(
                              padding: const EdgeInsets.all(13),
                              decoration: BoxDecoration(
                                color: enableCheckIn
                                    ? const Color(0xFF10B981).withValues(alpha: isDark ? 0.08 : 0.05)
                                    : surfaceBg,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: enableCheckIn
                                      ? const Color(0xFF10B981).withValues(alpha: 0.4)
                                      : borderCol,
                                  width: 1.2,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  InkWell(
                                    onTap: () => setDialogState(() => enableCheckIn = !enableCheckIn),
                                    borderRadius: BorderRadius.circular(8),
                                    child: Row(
                                      children: [
                                        SizedBox(
                                          width: 24,
                                          height: 24,
                                          child: Checkbox(
                                            value: enableCheckIn,
                                            activeColor: const Color(0xFF10B981),
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
                                            onChanged: (v) => setDialogState(() => enableCheckIn = v ?? true),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        const Icon(Icons.login_rounded, size: 17, color: Color(0xFF10B981)),
                                        const SizedBox(width: 6),
                                        const Expanded(
                                          child: Text(
                                            'Entrada (Ingreso)',
                                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (enableCheckIn) ...[
                                    const SizedBox(height: 10),
                                    // Botón de Selección de Hora Táctil
                                    InkWell(
                                      borderRadius: BorderRadius.circular(10),
                                      onTap: () async {
                                        final picked = await ModernTimePickerDialog.show(
                                          context: context,
                                          initialTime: inTime,
                                          title: 'Hora de Entrada',
                                          subtitle: 'Ingreso de ${journey.userName ?? "colaborador"}',
                                          primaryColor: const Color(0xFF10B981),
                                        );
                                        if (picked != null) {
                                          setDialogState(() => inTime = picked);
                                        }
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                        decoration: BoxDecoration(
                                          color: isDark ? const Color(0xFF0F172A) : Colors.white,
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.35)),
                                        ),
                                        child: Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Row(
                                              children: [
                                                const Icon(Icons.access_time_rounded, size: 18, color: Color(0xFF10B981)),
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
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF10B981).withValues(alpha: 0.15),
                                                borderRadius: BorderRadius.circular(6),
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
                                    // Selector de Estado de Entrada con Pastillas (Puntual vs Tardanza)
                                    Row(
                                      children: [
                                        Expanded(
                                          child: InkWell(
                                            onTap: () => setDialogState(() => inStatus = AttendanceStatus.ON_TIME),
                                            borderRadius: BorderRadius.circular(8),
                                            child: AnimatedContainer(
                                              duration: const Duration(milliseconds: 150),
                                              padding: const EdgeInsets.symmetric(vertical: 8),
                                              decoration: BoxDecoration(
                                                color: inStatus == AttendanceStatus.ON_TIME
                                                    ? const Color(0xFF10B981)
                                                    : surfaceBg,
                                                borderRadius: BorderRadius.circular(8),
                                                border: Border.all(
                                                  color: inStatus == AttendanceStatus.ON_TIME
                                                      ? const Color(0xFF10B981)
                                                      : borderCol,
                                                ),
                                              ),
                                              alignment: Alignment.center,
                                              child: Row(
                                                mainAxisAlignment: MainAxisAlignment.center,
                                                children: [
                                                  Icon(
                                                    Icons.check_circle_rounded,
                                                    size: 14,
                                                    color: inStatus == AttendanceStatus.ON_TIME ? Colors.white : const Color(0xFF10B981),
                                                  ),
                                                  const SizedBox(width: 5),
                                                  Text(
                                                    'Puntual',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight: FontWeight.bold,
                                                      color: inStatus == AttendanceStatus.ON_TIME ? Colors.white : (isDark ? Colors.white70 : Colors.black87),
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
                                            onTap: () => setDialogState(() => inStatus = AttendanceStatus.LATE),
                                            borderRadius: BorderRadius.circular(8),
                                            child: AnimatedContainer(
                                              duration: const Duration(milliseconds: 150),
                                              padding: const EdgeInsets.symmetric(vertical: 8),
                                              decoration: BoxDecoration(
                                                color: inStatus == AttendanceStatus.LATE
                                                    ? const Color(0xFFF59E0B)
                                                    : surfaceBg,
                                                borderRadius: BorderRadius.circular(8),
                                                border: Border.all(
                                                  color: inStatus == AttendanceStatus.LATE
                                                      ? const Color(0xFFF59E0B)
                                                      : borderCol,
                                                ),
                                              ),
                                              alignment: Alignment.center,
                                              child: Row(
                                                mainAxisAlignment: MainAxisAlignment.center,
                                                children: [
                                                  Icon(
                                                    Icons.warning_amber_rounded,
                                                    size: 14,
                                                    color: inStatus == AttendanceStatus.LATE ? Colors.white : const Color(0xFFF59E0B),
                                                  ),
                                                  const SizedBox(width: 5),
                                                  Text(
                                                    'Tardanza',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight: FontWeight.bold,
                                                      color: inStatus == AttendanceStatus.LATE ? Colors.white : (isDark ? Colors.white70 : Colors.black87),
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

                            // 2. SECCIÓN SALIDA (Tarjeta Ámbar / Sunset)
                            Container(
                              padding: const EdgeInsets.all(13),
                              decoration: BoxDecoration(
                                color: enableCheckOut
                                    ? const Color(0xFFF59E0B).withValues(alpha: isDark ? 0.08 : 0.05)
                                    : surfaceBg,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: enableCheckOut
                                      ? const Color(0xFFF59E0B).withValues(alpha: 0.4)
                                      : borderCol,
                                  width: 1.2,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  InkWell(
                                    onTap: () => setDialogState(() => enableCheckOut = !enableCheckOut),
                                    borderRadius: BorderRadius.circular(8),
                                    child: Row(
                                      children: [
                                        SizedBox(
                                          width: 24,
                                          height: 24,
                                          child: Checkbox(
                                            value: enableCheckOut,
                                            activeColor: const Color(0xFFF59E0B),
                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
                                            onChanged: (v) => setDialogState(() => enableCheckOut = v ?? false),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        const Icon(Icons.logout_rounded, size: 17, color: Color(0xFFF59E0B)),
                                        const SizedBox(width: 6),
                                        const Expanded(
                                          child: Text(
                                            'Salida (Refrigerio / Fin)',
                                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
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
                                        final picked = await ModernTimePickerDialog.show(
                                          context: context,
                                          initialTime: outTime,
                                          title: 'Hora de Salida',
                                          subtitle: 'Salida de ${journey.userName ?? "colaborador"}',
                                          primaryColor: const Color(0xFFF59E0B),
                                        );
                                        if (picked != null) {
                                          setDialogState(() => outTime = picked);
                                        }
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                        decoration: BoxDecoration(
                                          color: isDark ? const Color(0xFF0F172A) : Colors.white,
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.35)),
                                        ),
                                        child: Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Row(
                                              children: [
                                                const Icon(Icons.access_time_rounded, size: 18, color: Color(0xFFF59E0B)),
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
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                                                borderRadius: BorderRadius.circular(6),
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

                    // Barra Inferior de Acciones
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
                      decoration: BoxDecoration(
                        color: surfaceBg,
                        border: Border(top: BorderSide(color: borderCol, width: 0.8)),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: isSubmitting ? null : () => Navigator.of(ctx).pop(),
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
                                  icon: isSubmitting
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                        )
                                      : const Icon(Icons.save_rounded, size: 18),
                                  label: const Text(
                                    'Guardar Corrección',
                                    style: TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                  onPressed: isSubmitting
                                      ? null
                                      : () async {
                                          if (!enableCheckIn && !enableCheckOut) {
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              const SnackBar(content: Text('Debes habilitar al menos la Entrada o la Salida.')),
                                            );
                                            return;
                                          }

                                          setDialogState(() => isSubmitting = true);
                                          final scaffoldMessenger = ScaffoldMessenger.of(context);
                                          final nav = Navigator.of(ctx);

                                          final inStr = enableCheckIn
                                              ? '${inTime.hour.toString().padLeft(2, '0')}:${inTime.minute.toString().padLeft(2, '0')}'
                                              : null;
                                          final outStr = enableCheckOut
                                              ? '${outTime.hour.toString().padLeft(2, '0')}:${outTime.minute.toString().padLeft(2, '0')}'
                                              : null;

                                          try {
                                            final res = await AttendanceService.correctJourney(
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
                                                content: Text(res['message']?.toString() ?? 'Horarios corregidos exitosamente.'),
                                              ),
                                            );
                                            if (mounted) {
                                              _loadAllRecords();
                                                                        _loadMyRecords();
                                            }
                                          } catch (e) {
                                            setDialogState(() => isSubmitting = false);
                                            scaffoldMessenger.showSnackBar(
                                              SnackBar(
                                                backgroundColor: Colors.red,
                                                content: Text('Error al corregir horarios: $e'),
                                              ),
                                            );
                                          }
                                        },
                                ),
                              ),
                            ],
                          ),
                          if (journey.checkIn != null || journey.checkOut != null) ...[
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: TextButton.icon(
                                style: TextButton.styleFrom(
                                  foregroundColor: const Color(0xFFEF4444),
                                  visualDensity: VisualDensity.compact,
                                ),
                                icon: const Icon(Icons.delete_outline_rounded, size: 16),
                                label: const Text(
                                  'Eliminar Marca de Asistencia',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                ),
                                onPressed: isSubmitting
                                    ? null
                                    : () async {
                                        final scaffoldMessenger = ScaffoldMessenger.of(context);
                                        final nav = Navigator.of(ctx);

                                        final confirmDelete = await showDialog<bool>(
                                          context: context,
                                          builder: (deleteCtx) => AlertDialog(
                                            title: const Text('¿Eliminar Asistencia?'),
                                            content: Text(
                                              '¿Deseas eliminar este registro de asistencia de ${journey.userName} correspondiente al turno ${journey.shift == AttendanceShift.MORNING ? "Mañana" : "Tarde"} del ${journey.workDate}?',
                                            ),
                                            actions: [
                                              TextButton(
                                                onPressed: () => Navigator.of(deleteCtx).pop(false),
                                                child: const Text('Cancelar'),
                                              ),
                                              ElevatedButton(
                                                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFEF4444)),
                                                onPressed: () => Navigator.of(deleteCtx).pop(true),
                                                child: const Text('Sí, Eliminar', style: TextStyle(color: Colors.white)),
                                              ),
                                            ],
                                          ),
                                        );

                                        if (confirmDelete == true) {
                                          setDialogState(() => isSubmitting = true);

                                          try {
                                            if (journey.checkIn != null) {
                                              await AttendanceService.deleteAttendanceRecord(journey.checkIn!.id);
                                            }
                                            if (journey.checkOut != null && journey.checkOut?.id != journey.checkIn?.id) {
                                              await AttendanceService.deleteAttendanceRecord(journey.checkOut!.id);
                                            }
                                            nav.pop();
                                            scaffoldMessenger.showSnackBar(
                                              const SnackBar(
                                                backgroundColor: Colors.green,
                                                content: Text('Registro de asistencia eliminado exitosamente.'),
                                              ),
                                            );
                                            if (mounted) {
                                              _loadAllRecords();
                                                                        _loadMyRecords();
                                            }
                                          } catch (e) {
                                            setDialogState(() => isSubmitting = false);
                                            scaffoldMessenger.showSnackBar(
                                              SnackBar(
                                                backgroundColor: Colors.red,
                                                content: Text('Error al eliminar registro: $e'),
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

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([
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
            final canManageAttendance = user != null && (user.canManageAttendanceQr || isAdmin || isSupervisor);
            final canEditAttendance = user != null && (user.canEditAttendance || isAdmin || isSupervisor);

            if (canManageAttendance) {
              if (_allRecords.isEmpty && !_isLoadingAll) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) {
                    _loadAllRecords();
                  }
                });
              }
            }

            // Vista general para administradores y roles de gestión.
            if (canManageAttendance) {
              return Scaffold(
                backgroundColor: hasWallpaper ? Colors.transparent : ThemeService.scaffoldBg(context),
                appBar: AppBar(
                  backgroundColor: Colors.transparent,
                  elevation: 0,
                  title: Text(
                    isAdmin ? 'Control General' : 'Control Asistencias',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5, letterSpacing: -0.2),
                    overflow: TextOverflow.ellipsis,
                  ),
                  actions: [
                    IconButton(
                      icon: const Icon(Icons.person_add_alt_1_rounded),
                      tooltip: 'Marcacion Manual de Emergencia',
                      onPressed: _showManualAttendanceDialog,
                    ),
                    IconButton(
                      icon: _isGeneratingPdf
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.picture_as_pdf_rounded),
                      tooltip: 'Exportar Reporte PDF (Entradas y Salidas)',
                      onPressed: _isGeneratingPdf ? null : _exportPdfReport,
                    ),
                  ],
                ),
                body: _buildJourneyList(
                  ShiftJourneyRecord.groupFromRecords(_allRecords),
                  _isLoadingAll,
                  _loadAllRecords,
                  showUserName: true,
                  canEdit: canEditAttendance,
                ),
              );
            }

            // 2. Colaborador Regular: Solo su propio historial de jornadas
            if (!_hasFetchedMy && !_isLoadingMy) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _loadMyRecords();
              });
            }
            return Scaffold(
              backgroundColor: hasWallpaper ? Colors.transparent : ThemeService.scaffoldBg(context),
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                elevation: 0,
                title: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'Historial de Asistencias',
                            style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16.5, letterSpacing: -0.2),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              body: _buildJourneyList(
                ShiftJourneyRecord.groupFromRecords(_myRecords),
                _isLoadingMy,
                _loadMyRecords,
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
    required bool showUserName,
    bool canEdit = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = ThemeService.primaryColor(context);

    if (isLoading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 32,
              height: 32,
              child: CircularProgressIndicator(
                strokeWidth: 2.8,
                valueColor: AlwaysStoppedAnimation<Color>(primaryColor),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Cargando historial de asistencias...',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: ThemeService.subtextColor(context),
              ),
            ),
          ],
        ),
      );
    }

    if (journeys.isEmpty) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        color: primaryColor,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(32),
          children: [
            const SizedBox(height: 50),
            Center(
              child: Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  color: primaryColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                  border: Border.all(color: primaryColor.withValues(alpha: 0.25)),
                ),
                child: Icon(
                  Icons.assignment_late_outlined,
                  size: 38,
                  color: primaryColor,
                ),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'No se encontraron jornadas registradas',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5),
            ),
            const SizedBox(height: 8),
            Text(
              'Tus asistencias aparecerán aquí automáticamente cada vez que marques entrada y salida en la institución.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
              ),
            ),
          ],
        ),
      );
    }

    final activeSearch = showUserName ? _searchQuery : '';
    final query = activeSearch.trim().toLowerCase();
    final filtered = query.isEmpty
        ? journeys
        : journeys.where((journey) {
            return (journey.userName ?? '').toLowerCase().contains(query) ||
                (journey.userDocument ?? '').toLowerCase().contains(query) ||
                (journey.userEmail ?? '').toLowerCase().contains(query) ||
                journey.workDate.toLowerCase().contains(query);
          }).toList();
    final headerCount = showUserName ? 1 : 0;

    return RefreshIndicator(
      onRefresh: onRefresh,
      color: primaryColor,
      child: Responsive.constrained(
        context,
        maxTabletWidth: 860,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          itemCount: filtered.isEmpty ? headerCount + 1 : filtered.length + headerCount,
          itemBuilder: (context, index) {
            if (showUserName && index == 0) {
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                child: TextField(
                      controller: _searchController,
                      onChanged: (val) {
                        setState(() => _searchQuery = val);
                      },
                      decoration: InputDecoration(
                        hintText: 'Buscar por colaborador, DNI o fecha...',
                        hintStyle: TextStyle(
                          fontSize: 12,
                          color: isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8),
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
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: _cardBorder(context), width: 1.1),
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
                          borderSide: BorderSide(color: primaryColor, width: 1.4),
                        ),
                      ),
                ),
              );
            }

            if (filtered.isEmpty) {
              return Container(
                margin: const EdgeInsets.only(top: 14),
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: _cardBg(context),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: _cardBorder(context)),
                ),
                child: Column(
                  children: [
                    Icon(
                      Icons.filter_list_off_rounded,
                      size: 40,
                      color: ThemeService.subtextColor(context),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Sin registros para este filtro',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'No se encontraron jornadas que coincidan con la categoría seleccionada.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: ThemeService.subtextColor(context),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextButton.icon(
                      onPressed: () {
                        _searchController.clear();
                        setState(() {
                          _searchQuery = '';
                        });
                      },
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('Mostrar todas las jornadas'),
                    ),
                  ],
                ),
              );
            }

            final journey = filtered[index - headerCount];
            return ShiftJourneyCard(
              journey: journey,
              showUserName: showUserName,
              onEdit: canEdit ? () => _showEditJourneyDialog(journey) : null,
            );
          },
        ),
      ),
    );
  }


}

