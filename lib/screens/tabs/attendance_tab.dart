import '../../widgets/app_snack_bar.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import '../../utils/responsive.dart';
import '../../models/attendance_model.dart';
import '../../models/user_model.dart';
import '../../services/storage_service.dart';
import '../../services/attendance_service.dart';
import '../../services/pdf_report_service.dart';
import '../../widgets/photo_viewer_dialog.dart';
import '../../widgets/dashboard_user_header.dart';
import '../../widgets/pdf_preview_screen.dart';
import '../../services/theme_service.dart';
import '../../services/wallpaper_service.dart';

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
    if (StorageService.currentUser?.isSupervisor == true) {
      _allRecords = AttendanceService.getCachedAllRecords();
      _loadAllRecords();
      _allRecordsRefreshTimer = Timer.periodic(const Duration(minutes: 1), (_) {
        if (mounted && !_isLoadingAll) _loadAllRecords();
      });
    } else {
      _myRecords = AttendanceService.getCachedMyRecords();
      _isLoadingMy = _myRecords.isEmpty;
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
        const AppSnackBar(content: Text('No hay asistencias para el alcance seleccionado.')),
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
      final built = await PdfReportService.buildReportDocument(
        records: records,
        currentUser: user,
        reportScope: scopeLabel,
      );
      if (!mounted) return;
      final savedName = await PdfPreviewScreen.show(
        context,
        document: built.document,
        fileName: built.fileName,
        title: 'Reporte de Asistencia',
      );
      _showSavedReport(savedName);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          AppSnackBar(content: Text('Error al generar PDF: $error'), backgroundColor: Colors.red),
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
    messenger.showSnackBar(AppSnackBar(content: Text('PDF guardado: $fileName')));
  }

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
              Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 14),
                child: DashboardUserHeader(
                  user: user,
                  onAvatarTap: user.photoUrl?.isNotEmpty == true
                      ? () => PhotoViewerDialog.show(
                            context,
                            photoUrl: user.photoUrl!,
                            userName: user.fullName,
                            subtitle: user.role.displayName,
                          )
                      : null,
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  tooltip: 'Generar PDF de asistencias',
                  onPressed: _isGeneratingPdf ? null : () => _exportSupervisorPdfReport(user),
                  icon: _isGeneratingPdf
                      ? const SizedBox(width: 19, height: 19, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.picture_as_pdf_rounded),
                  color: teal,
                ),
              ),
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
    final effectiveUser = user ??
        UserModel(
          id: '',
          email: '',
          fullName: 'Colaborador',
          role: UserRole.USER,
        );
    final subtitle = effectiveUser.position?.isNotEmpty == true
        ? effectiveUser.position!
        : effectiveUser.role.displayName;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      decoration: BoxDecoration(
        color: _cardBg(context),
        border: Border(bottom: BorderSide(color: _cardBorder(context))),
      ),
      child: DashboardUserHeader(
        user: effectiveUser,
        subtitle: subtitle,
        offlineLabel: 'Offline',
      ),
    );
  }

  Widget _buildCleanJourneyItem(
    BuildContext context,
    ShiftJourneyRecord journey,
  ) {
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
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  runSpacing: 4,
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
                        Flexible(
                          child: Text(
                            () {
                              final office = StorageService.currentUser?.officeLocation?.trim();
                              return (office != null && office.isNotEmpty)
                                  ? '$office · $shiftLabel'
                                  : shiftLabel;
                            }(),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: isDark
                                  ? const Color(0xFF94A3B8)
                                  : const Color(0xFF64748B),
                            ),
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
            final isSupervisor = user != null && user.isSupervisor;
            if (isSupervisor) {
              if (_allRecords.isEmpty && !_isLoadingAll && !_hasFetchedAll) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _loadAllRecords();
                });
              }
              return _buildSupervisorHistory(user);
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

    final filtered = baseForStats.where((journey) {
      if (_selectedShiftFilter == 'Mañana' &&
          journey.shift != AttendanceShift.MORNING) {
        return false;
      }
      if (_selectedShiftFilter == 'Tarde' &&
          journey.shift != AttendanceShift.AFTERNOON) {
        return false;
      }
      return true;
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

                // Selector de mes y acciones de asistencia.
                Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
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
