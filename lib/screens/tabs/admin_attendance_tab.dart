import 'dart:async';
import 'package:flutter/material.dart';
import '../../models/attendance_model.dart';
import '../../models/daily_roster.dart';
import '../../models/user_model.dart';
import '../../services/api_client.dart';
import '../../services/attendance_service.dart';
import '../../services/pdf_report_service.dart';
import '../../services/storage_service.dart';
import '../../services/theme_service.dart';
import '../../services/wallpaper_service.dart';
import '../../utils/normalize_search.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_cached_avatar.dart';
import '../../widgets/dashboard_user_header.dart';
import '../../widgets/pdf_preview_screen.dart';

class AdminAttendanceTab extends StatefulWidget {
  const AdminAttendanceTab({super.key, required this.active});
  final bool active;

  @override
  State<AdminAttendanceTab> createState() => _AdminAttendanceTabState();
}

class _AdminAttendanceTabState extends State<AdminAttendanceTab>
    with WidgetsBindingObserver {
  final _search = TextEditingController();
  Timer? _timer;
  DailyRoster? _data;
  UserRole? _role;
  DailyStatus? _status;
  String? _error;
  bool _loading = false;
  bool _exportingPdf = false;
  bool _foreground = true;
  bool _showHistory = false;
  List<AttendanceModel> _history = [];
  bool _historyLoading = false;
  String? _historyError;
  String? _selectedMonth;
  static const _teal = Color(0xff004e4f);
  bool get _dark => Theme.of(context).brightness == Brightness.dark;
  Color get _border =>
      _dark ? ThemeService.cardBorder(context) : const Color(0xffbdcbcb);
  Color get _surface => _dark ? ThemeService.cardBg(context) : Colors.white;
  Color get _soft => _dark
      ? Theme.of(context).colorScheme.surfaceContainerHigh
      : const Color(0xfff1f4f3);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _watch();
  }

  @override
  void didUpdateWidget(covariant AdminAttendanceTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _watch();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _watch();
  }

  void _watch() {
    _timer?.cancel();
    if (!widget.active || !_foreground) return;
    _load();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        AttendanceService.getDailyRoster().then<DailyRoster?>((v) => v),
        AttendanceService.refreshAllRecordsFromServer()
            .then<List<AttendanceModel>?>((v) => v)
            .catchError((_) => null),
      ]);
      if (!mounted) return;
      final next = results[0] as DailyRoster?;
      final nextHistory = results[1] as List<AttendanceModel>?;
      setState(() {
        _data = next;
        _error = null;
        if (nextHistory != null) {
          _history = List<AttendanceModel>.of(nextHistory)
            ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
          _historyError = null;
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is ApiException && error.statusCode != 404
            ? error.message
            : 'No se pudo actualizar la asistencia.';
        final today = DailyRoster.peruDate(DateTime.now());
        if (_data?.workDate != today ||
            (error is ApiException && [401, 403].contains(error.statusCode))) {
          _data = null;
        }
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadHistory() async {
    if (_historyLoading) return;
    setState(() {
      _historyLoading = true;
      if (_history.isEmpty) {
        _history = List<AttendanceModel>.of(
          AttendanceService.getCachedAllRecords(),
        )..sort((a, b) => b.timestamp.compareTo(a.timestamp));
      }
    });
    try {
      final records = await AttendanceService.refreshAllRecordsFromServer();
      if (!mounted) return;
      setState(() {
        _history = List<AttendanceModel>.of(records)
          ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
        _historyError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _historyError = error is ApiException
            ? error.message
            : 'No se pudo cargar el historial.';
      });
    } finally {
      if (mounted) setState(() => _historyLoading = false);
    }
  }

  static String _monthKey(DateTime dt) {
    final local = dt.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}';
  }

  static String _monthLabel(String ym) {
    const months = [
      'Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun',
      'Jul', 'Ago', 'Set', 'Oct', 'Nov', 'Dic',
    ];
    final parts = ym.split('-');
    if (parts.length != 2) return ym;
    final m = int.tryParse(parts[1]) ?? 1;
    return '${months[(m - 1).clamp(0, 11)]} ${parts[0]}';
  }

  @override
  Widget build(BuildContext context) {
    final user = StorageService.currentUser;
    final rows = _data?.entries
            .where((e) => _role == null || e.person.role == _role)
            .toList() ??
        const <DailyEntry>[];
    final query = normalizeSearch(_search.text);
    final visible = rows
        .where((e) =>
            (_status == null || e.status == _status) &&
            e.searchKey.contains(query))
        .toList();
    final present = rows.where((e) => e.status == DailyStatus.present).length;
    final lateCount =
        rows.where((e) => e.status == DailyStatus.lateArrival).length;
    final recorded = present + lateCount;
    final months = _history
        .map((r) => _monthKey(r.timestamp))
        .toSet()
        .toList()
      ..sort((a, b) => b.compareTo(a));
    final visibleHistory = _history.where((r) {
      if (user != null && r.userId == user.id) {
        return false;
      }
      if (_selectedMonth != null && _monthKey(r.timestamp) != _selectedMonth) {
        return false;
      }
      if (query.isEmpty) return true;
      final hay = normalizeSearch(
        '${r.userName ?? ''} ${r.userEmail ?? ''} ${r.userDocument ?? ''} ${r.observation ?? ''}',
      );
      return hay.contains(query);
    }).toList();

    return SafeArea(
        child: ColoredBox(
      color: WallpaperService.currentWallpaper.hasWallpaper
          ? Colors.transparent
          : (_dark
              ? ThemeService.scaffoldBg(context)
              : const Color(0xfff7faf9)),
      child: Responsive.constrained(context,
          maxTabletWidth: 720,
          child: RefreshIndicator(
            onRefresh: _showHistory ? _loadHistory : _load,
            color: _teal,
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 22),
              itemCount: (_showHistory ? visibleHistory.length : visible.length) + 1,
              itemBuilder: (context, index) {
                if (index > 0) {
                  return _showHistory
                      ? _historyCard(visibleHistory[index - 1])
                      : _entry(visible[index - 1]);
                }
                return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (user != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 10, 4, 14),
                          child: DashboardUserHeader(user: user),
                        ),
                      Row(children: [
                        const Expanded(
                          child: Text(
                            'Control de asistencia',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        if (_showHistory || _data != null) ...[
                          IconButton(
                            tooltip: 'Generar PDF',
                            onPressed: _exportingPdf
                                ? null
                                : () => _onExportPdfPressed(
                                    visible, visibleHistory, user),
                            icon: _exportingPdf
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2),
                                  )
                                : const Icon(Icons.picture_as_pdf_rounded),
                            color: _teal,
                          ),
                          if (!_showHistory && _data != null)
                            Semantics(
                                label:
                                    '$recorded de ${rows.length} personas con entrada',
                                excludeSemantics: true,
                                child: _badge('$recorded  /  ${rows.length}',
                                    DailyStatus.present,
                                    wide: true)),
                        ],
                      ]),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: _box(_soft, 26),
                        child: Row(children: [
                          Expanded(
                            child: _pill(
                              'Hoy',
                              !_showHistory,
                              () => setState(() => _showHistory = false),
                              segment: true,
                            ),
                          ),
                          Expanded(
                            child: _pill(
                              'Historial',
                              _showHistory,
                              () {
                                setState(() => _showHistory = true);
                                if (_history.isEmpty) _loadHistory();
                              },
                              segment: true,
                            ),
                          ),
                        ]),
                      ),
                      Divider(
                          height: 22, color: _border.withValues(alpha: 0.65)),
                      if (_showHistory) ...[
                        if (_historyError != null) ...[
                          Text(_historyError!),
                          TextButton(
                            onPressed: _historyLoading ? null : _loadHistory,
                            child: const Text('Reintentar'),
                          ),
                        ],
                        if (_history.isEmpty && _historyLoading)
                          const Padding(
                            padding: EdgeInsets.all(36),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else ...[
                          TextField(
                            controller: _search,
                            onChanged: (_) => setState(() {}),
                            style: const TextStyle(fontSize: 14),
                            decoration: InputDecoration(
                              isDense: true,
                              filled: true,
                              fillColor: _surface,
                              hintText: 'Nombre, correo o DNI',
                              hintStyle: const TextStyle(fontSize: 13),
                              prefixIcon:
                                  const Icon(Icons.search_rounded, size: 19),
                              prefixIconConstraints: const BoxConstraints(
                                  minWidth: 40, minHeight: 40),
                              suffixIcon: _search.text.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'Limpiar búsqueda',
                                      icon: const Icon(Icons.close, size: 18),
                                      onPressed: () => setState(_search.clear)),
                              contentPadding: const EdgeInsets.symmetric(
                                  vertical: 11, horizontal: 14),
                              enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(24),
                                  borderSide: BorderSide(color: _border)),
                              focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(24),
                                  borderSide: BorderSide(
                                      color:
                                          ThemeService.primaryColor(context))),
                            ),
                          ),
                          const SizedBox(height: 9),
                          Wrap(spacing: 5, runSpacing: 6, children: [
                            _pill(
                              'Todos',
                              _selectedMonth == null,
                              () => setState(() => _selectedMonth = null),
                            ),
                            for (final ym in months)
                              _pill(
                                _monthLabel(ym),
                                _selectedMonth == ym,
                                () => setState(() => _selectedMonth = ym),
                              ),
                          ]),
                          const SizedBox(height: 18),
                          Row(children: [
                            const Expanded(
                              child: Text(
                                'Historial general',
                                style: TextStyle(
                                    fontSize: 16, fontWeight: FontWeight.w700),
                              ),
                            ),
                            Text(
                              '${visibleHistory.length} ${visibleHistory.length == 1 ? 'registro' : 'registros'}',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ]),
                          const SizedBox(height: 10),
                          if (visibleHistory.isEmpty)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 30),
                              child: Text(
                                'Sin registros históricos con estos filtros.',
                                textAlign: TextAlign.center,
                              ),
                            ),
                        ],
                      ] else ...[
                      if (_error != null) ...[
                        Text(_error!),
                        if (_data != null)
                          const Text(
                              'Se muestran los últimos datos disponibles.'),
                        TextButton(
                            onPressed: _loading ? null : _load,
                            child: const Text('Reintentar')),
                      ],
                      if (_data == null && _loading)
                        const Padding(
                            padding: EdgeInsets.all(36),
                            child: Center(child: CircularProgressIndicator())),
                      if (_data != null) ...[
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: _box(_soft, 26),
                          child: Row(children: [
                            for (final pair in const <UserRole?, String>{
                              null: 'Todos',
                              UserRole.SUPERVISOR: 'Supervisores',
                              UserRole.USER: 'Usuarios'
                            }.entries)
                              Expanded(
                                  child: _pill(pair.value, _role == pair.key,
                                      () => setState(() => _role = pair.key),
                                      segment: true)),
                          ]),
                        ),
                        const SizedBox(height: 18),
                        Row(children: [
                          Expanded(
                              child: _metric(
                                  'Presentes',
                                  present,
                                  _dark
                                      ? const Color(0xff7ee9bd)
                                      : const Color(0xff08714d))),
                          const SizedBox(width: 8),
                          Expanded(
                              child: _metric(
                                  'Tardanzas',
                                  lateCount,
                                  _dark
                                      ? const Color(0xffffaa92)
                                      : const Color(0xffb33919))),
                          const SizedBox(width: 8),
                          Expanded(
                              child: _metric(
                                  'Pendientes',
                                  rows.length - recorded,
                                  Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant)),
                        ]),
                        const SizedBox(height: 20),
                        TextField(
                          controller: _search,
                          onChanged: (_) => setState(() {}),
                          style: const TextStyle(fontSize: 14),
                          decoration: InputDecoration(
                            isDense: true,
                            filled: true,
                            fillColor: _surface,
                            hintText: 'Nombre o área / oficina',
                            hintStyle: const TextStyle(fontSize: 13),
                            prefixIcon:
                                const Icon(Icons.search_rounded, size: 19),
                            prefixIconConstraints: const BoxConstraints(
                                minWidth: 40, minHeight: 40),
                            suffixIcon: _search.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: 'Limpiar búsqueda',
                                    icon: const Icon(Icons.close, size: 18),
                                    onPressed: () => setState(_search.clear)),
                            contentPadding: const EdgeInsets.symmetric(
                                vertical: 11, horizontal: 14),
                            enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(24),
                                borderSide: BorderSide(color: _border)),
                            focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(24),
                                borderSide: BorderSide(
                                    color: ThemeService.primaryColor(context))),
                          ),
                        ),
                        const SizedBox(height: 9),
                        Wrap(spacing: 5, runSpacing: 6, children: [
                          for (final status in <DailyStatus?>[
                            null,
                            ...DailyStatus.values
                          ])
                            _pill(status?.label ?? 'Todos', status == _status,
                                () => setState(() => _status = status)),
                        ]),
                        const SizedBox(height: 20),
                        Row(children: [
                          const Expanded(
                              child: Text('Registros de hoy',
                                  style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700))),
                          Text(
                              '${visible.length} ${visible.length == 1 ? 'mostrado' : 'mostrados'}',
                              style: const TextStyle(fontSize: 12)),
                        ]),
                        const SizedBox(height: 10),
                        if (visible.isEmpty)
                          Padding(
                              padding: const EdgeInsets.symmetric(vertical: 30),
                              child: Text(
                                  rows.isEmpty
                                      ? 'No hay personas en este grupo.'
                                      : 'No hay coincidencias con estos filtros.',
                                  textAlign: TextAlign.center)),
                      ],
                      ],
                    ]);
              },
            ),
          )),
    ));
  }

  BoxDecoration _box(Color color, double radius) => BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: _border),
      );

  Widget _pill(String label, bool selected, VoidCallback onTap,
      {bool segment = false}) {
    return Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? _teal : _soft,
          shape: StadiumBorder(
              side: segment || selected
                  ? BorderSide.none
                  : BorderSide(color: _border)),
          child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: onTap,
              child: Padding(
                padding: EdgeInsets.symmetric(
                    horizontal: segment ? 3 : 13, vertical: 9),
                child: Text(label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 12,
                        color: selected
                            ? Colors.white
                            : Theme.of(context).colorScheme.onSurface,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500)),
              )),
        ));
  }

  Widget _metric(String label, int count, Color color) => Container(
        decoration: _box(_surface, 20),
        padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 4),
          Text('$count',
              style: TextStyle(
                  fontSize: 22, fontWeight: FontWeight.w800, color: color)),
        ]),
      );

  Widget _badge(String text, DailyStatus status, {bool wide = false}) {
    final (bg, fg) = switch (status) {
      DailyStatus.present => (const Color(0xffcef3df), const Color(0xff064b3a)),
      DailyStatus.lateArrival => (
          const Color(0xffffd3c6),
          const Color(0xff80280c)
        ),
      DailyStatus.pending => (const Color(0xffecefee), const Color(0xff364451)),
    };
    return Container(
      decoration:
          BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      padding: EdgeInsets.symmetric(horizontal: wide ? 17 : 9, vertical: 5),
      child: Text(text,
          style:
              TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }

  Widget _entry(DailyEntry entry) {
    final supervisor = entry.person.isSupervisor;
    final role = supervisor ? 'Supervisor' : 'Usuario';
    return Container(
      key: ValueKey(entry.person.id),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: _box(_surface, 20),
      child: Row(children: [
        AppCachedAvatar(
            imageUrl: entry.person.photoUrl,
            name: entry.person.fullName,
            size: 40,
            backgroundColor:
                supervisor ? const Color(0xff0e6868) : const Color(0xffecefee),
            textColor: supervisor ? Colors.white : const Color(0xff102030)),
        const SizedBox(width: 14),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(entry.person.fullName,
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 5),
          Wrap(
              spacing: 5,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                        color: supervisor
                            ? const Color(0xffdbe7e6)
                            : const Color(0xffecefee),
                        borderRadius: BorderRadius.circular(20)),
                    child: Text(role,
                        style: const TextStyle(
                            color: Color(0xff143839),
                            fontSize: 11,
                            fontWeight: FontWeight.w600))),
                Text(entry.site, style: const TextStyle(fontSize: 12)),
              ]),
        ])),
        const SizedBox(width: 6),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(entry.hour,
              style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()])),
          const SizedBox(height: 5),
          _badge(entry.status.label, entry.status),
        ]),
      ]),
    );
  }

  Widget _historyCard(AttendanceModel record) {
    final local = record.timestamp.toLocal();
    final dateStr =
        '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year}';
    final timeStr =
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    final status = switch (record.status) {
      AttendanceStatus.LATE => DailyStatus.lateArrival,
      _ => DailyStatus.present,
    };
    final name = (record.userName != null && record.userName!.trim().isNotEmpty)
        ? record.userName!.trim()
        : (record.userEmail ?? record.userId);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: _box(_surface, 20),
      child: Row(children: [
        AppCachedAvatar(
          imageUrl: null,
          name: name,
          size: 40,
          backgroundColor: ThemeService.containerColor(context),
          textColor: ThemeService.primaryColor(context),
          borderRadius: BorderRadius.circular(20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 5),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xffecefee),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      '${record.type.label} · ${record.shift.label}',
                      style: const TextStyle(
                        color: Color(0xff143839),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(dateStr, style: const TextStyle(fontSize: 12)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 6),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(
            timeStr,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 5),
          _badge(record.status.label, status),
        ]),
      ]),
    );
  }

  Future<void> _onExportPdfPressed(
    List<DailyEntry> visible,
    List<AttendanceModel> visibleHistory,
    UserModel? currentUser,
  ) async {
    if (_showHistory) {
      await _exportHistoryPdf(visibleHistory, currentUser);
      return;
    }

    final scope = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: _surface,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(left: 4, bottom: 8),
                child: Text(
                  'Generar reporte PDF',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.groups_rounded),
                title: const Text('Todo el historial (Supervisores y usuarios)'),
                subtitle: const Text('Incluye todas las asistencias registradas'),
                onTap: () => Navigator.pop(sheetContext, 'history'),
              ),
              ListTile(
                leading: const Icon(Icons.today_rounded),
                title: const Text('Solo asistencias de hoy'),
                subtitle: const Text('Solo las marcaciones del día actual'),
                onTap: () => Navigator.pop(sheetContext, 'daily'),
              ),
            ],
          ),
        ),
      ),
    );
    if (scope == null || !mounted) return;

    if (scope == 'daily') {
      await _exportDailyPdf(visible, currentUser);
      return;
    }

    if (_history.isEmpty) {
      await _loadHistory();
      if (!mounted) return;
      final refreshed = _history
          .where((r) => currentUser == null || r.userId != currentUser.id)
          .toList();
      await _exportHistoryPdf(refreshed, currentUser);
      return;
    }

    await _exportHistoryPdf(visibleHistory, currentUser);
  }

  Future<void> _exportHistoryPdf(
    List<AttendanceModel> records,
    UserModel? currentUser,
  ) async {
    final user = currentUser ?? StorageService.currentUser;
    if (user == null || _exportingPdf) return;
    if (records.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No hay registros históricos para generar el PDF.'),
        ),
      );
      return;
    }
    setState(() => _exportingPdf = true);
    try {
      final scope = _selectedMonth != null
          ? 'Historial ${_monthLabel(_selectedMonth!)}'
          : 'Historial general';
      final built = await PdfReportService.buildReportDocument(
        records: records,
        currentUser: user,
        dateFilter: _selectedMonth,
        reportScope: scope,
      );
      if (!mounted) return;
      final savedName = await PdfPreviewScreen.show(
        context,
        document: built.document,
        fileName: built.fileName,
        title: 'Reporte de Asistencia',
      );
      if (mounted && savedName != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('PDF guardado: $savedName')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al generar PDF: $error'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  Future<void> _exportDailyPdf(
    List<DailyEntry> visible,
    UserModel? currentUser,
  ) async {
    final user = currentUser ?? StorageService.currentUser;
    if (user == null || _data == null || _exportingPdf) return;

    final records = visible
        .where((e) => e.checkIn != null)
        .map((e) {
          final peruTime = e.checkIn!.toUtc().subtract(const Duration(hours: 5));
          return AttendanceModel(
            id: '${_data!.workDate}_${e.person.id}',
            userId: e.person.id,
            userName: e.person.fullName,
            userEmail: e.person.email,
            userDocument: e.person.documentNumber,
            timestamp: e.checkIn!.toLocal(),
            type: AttendanceType.CHECK_IN,
            status: e.status == DailyStatus.lateArrival
                ? AttendanceStatus.LATE
                : AttendanceStatus.ON_TIME,
            shift: peruTime.hour >= 13
                ? AttendanceShift.AFTERNOON
                : AttendanceShift.MORNING,
            workDate: _data!.workDate,
            observation: e.site,
          );
        })
        .toList();

    if (records.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No hay marcaciones registradas para generar el PDF.'),
        ),
      );
      return;
    }

    setState(() => _exportingPdf = true);
    try {
      final built = await PdfReportService.buildReportDocument(
        records: records,
        currentUser: user,
        dateFilter: _data!.workDate,
        reportScope: 'Control de asistencia diario',
      );
      if (!mounted) return;
      final savedName = await PdfPreviewScreen.show(
        context,
        document: built.document,
        fileName: built.fileName,
        title: 'Reporte de Asistencia',
      );
      if (mounted && savedName != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('PDF guardado: $savedName')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al generar PDF: $error'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }
}
