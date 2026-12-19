import '../../utils/normalize_search.dart';
import 'package:flutter/material.dart';

import '../../models/attendance_model.dart';
import '../../models/user_model.dart';
import '../../services/attendance_service.dart';
import '../../services/storage_service.dart';
import '../../services/theme_service.dart';
import '../../services/users_service.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_cached_avatar.dart';

enum _TeamAttendanceFilter { all, onTime, late, registered, pending }

class TeamAttendanceTodayScreen extends StatefulWidget {
  final AttendanceType initialType;

  const TeamAttendanceTodayScreen({
    super.key,
    this.initialType = AttendanceType.CHECK_IN,
  });

  @override
  State<TeamAttendanceTodayScreen> createState() =>
      _TeamAttendanceTodayScreenState();
}

class _TeamAttendanceTodayScreenState extends State<TeamAttendanceTodayScreen> {
  final TextEditingController _searchController = TextEditingController();
  List<UserModel> _users = [];
  List<AttendanceModel> _records = [];
  bool _isLoading = true;
  String _query = '';
  _TeamAttendanceFilter _filter = _TeamAttendanceFilter.all;
  late AttendanceType _selectedType = widget.initialType;

  @override
  void initState() {
    super.initState();
    _loadToday();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadToday() async {
    try {
      final results = await Future.wait([
        UsersService.findAll(),
        AttendanceService.getAllRecords(),
      ]);
      final now = DateTime.now();
      final records = (results[1] as List<AttendanceModel>).where((record) =>
          record.timestamp.year == now.year &&
          record.timestamp.month == now.month &&
          record.timestamp.day == now.day).toList();
      if (!mounted) return;
      setState(() {
        _users = (results[0] as List<UserModel>)
            .where((user) => user.isActive)
            .toList();
        _records = records;
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  List<_TeamAttendanceRow> get _allRows {
    final currentUser = StorageService.currentUser;
    final usersById = {
      for (final user in _users)
        if (user.id != currentUser?.id) user.id: user,
    };
    final checkIns = <String, AttendanceModel>{};
    final checkOuts = <String, AttendanceModel>{};
    for (final record in _records) {
      if (!usersById.containsKey(record.userId)) continue;
      final key = '${record.userId}_${record.shift.name}';
      final target = record.type == AttendanceType.CHECK_IN ? checkIns : checkOuts;
      final previous = target[key];
      final isEarlierCheckIn = record.type == AttendanceType.CHECK_IN &&
          previous != null &&
          record.timestamp.isBefore(previous.timestamp);
      final isLaterCheckOut = record.type == AttendanceType.CHECK_OUT &&
          previous != null &&
          record.timestamp.isAfter(previous.timestamp);
      if (previous == null || isEarlierCheckIn || isLaterCheckOut) {
        target[key] = record;
      }
    }

    final rows = <_TeamAttendanceRow>[];
    final keys = _selectedType == AttendanceType.CHECK_IN
        ? checkIns.keys.toSet()
        : {...checkOuts.keys, ...checkIns.keys};
    for (final key in keys) {
      final split = key.lastIndexOf('_');
      final userId = key.substring(0, split);
      final user = usersById[userId];
      final entry = checkIns[key];
      final exit = checkOuts[key];
      final displayedRecord = _selectedType == AttendanceType.CHECK_IN
          ? entry
          : exit;
      final isPending = _selectedType == AttendanceType.CHECK_OUT &&
          entry != null &&
          exit == null;
      if (user != null && (displayedRecord != null || isPending)) {
        rows.add(_TeamAttendanceRow(
          user: user,
          shift: entry?.shift ?? exit!.shift,
          entry: entry,
          attendance: displayedRecord,
          isPending: isPending,
        ));
      }
    }

    return rows..sort(_compareRows);
  }

  List<_TeamAttendanceRow> get _rows {
    final normalizedQuery = normalizeSearch(_query);
    return _allRows.where((row) {
      final statusMatches = switch (_filter) {
        _TeamAttendanceFilter.all => true,
        _TeamAttendanceFilter.onTime =>
          !row.isPending && row.entry?.status != AttendanceStatus.LATE,
        _TeamAttendanceFilter.late =>
          !row.isPending && row.entry?.status == AttendanceStatus.LATE,
        _TeamAttendanceFilter.registered => !row.isPending,
        _TeamAttendanceFilter.pending => row.isPending,
      };
      final queryMatches = normalizedQuery.isEmpty ||
          normalizeSearch(row.user.fullName).contains(normalizedQuery) ||
          normalizeSearch(row.user.officeSearch).contains(normalizedQuery);
      return statusMatches && queryMatches;
    }).toList()..sort(_compareRows);
  }

  int _compareRows(_TeamAttendanceRow a, _TeamAttendanceRow b) {
    final shiftCompare = a.shift.index.compareTo(b.shift.index);
    if (shiftCompare != 0) return shiftCompare;
    final aTime = a.attendance?.timestamp;
    final bTime = b.attendance?.timestamp;
    if (aTime == null) return bTime == null ? a.user.fullName.compareTo(b.user.fullName) : 1;
    if (bTime == null) return -1;
    return aTime.compareTo(bTime);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final background = ThemeService.scaffoldBg(context);
    final surface = ThemeService.cardBg(context);
    final border = ThemeService.cardBorder(context);
    final ink = dark ? Colors.white : const Color(0xFF111827);
    final muted = dark ? const Color(0xFFB8C4C9) : const Color(0xFF475467);
    final rows = _rows;
    final today = DateTime.now();
    final dateLabel = '${today.day} ${_monthAbbreviation(today.month)}';

    return Scaffold(
      backgroundColor: background,
      body: SafeArea(
        child: Column(children: [
          Container(
            height: 58,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: surface,
              border: Border(bottom: BorderSide(color: border)),
            ),
            child: Row(children: [
              IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: Icon(Icons.arrow_back_rounded, color: ink),
                tooltip: 'Volver',
              ),
              Expanded(child: Text('Asistencias del equipo', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontSize: 16, fontWeight: FontWeight.w700))),
              Container(padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6), decoration: BoxDecoration(color: dark ? const Color(0xFF202B2F) : const Color(0xFFF1F3F3), borderRadius: BorderRadius.circular(18)), child: Text(dateLabel, style: TextStyle(color: muted, fontSize: 11, fontWeight: FontWeight.w600))),
              const SizedBox(width: 8),
            ]),
          ),
          Expanded(child: RefreshIndicator(
            onRefresh: _loadToday,
            color: const Color(0xFF005653),
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(11, 14, 11, 24),
              child: Responsive.constrained(context, maxTabletWidth: 600, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _typeSelector(ink, border),
                const SizedBox(height: 12),
                SizedBox(height: 40, child: TextField(
                  controller: _searchController,
                  onChanged: (value) => setState(() => _query = value),
                  style: TextStyle(color: ink, fontSize: 12),
                  decoration: InputDecoration(
                    hintText: 'Nombre, rol o área / oficina',
                    hintStyle: TextStyle(color: muted, fontSize: 12),
                    prefixIcon: Icon(Icons.search_rounded, size: 18, color: muted),
                    filled: true,
                    fillColor: surface,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide(color: border)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide(color: border)),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: const BorderSide(color: Color(0xFF005653))),
                  ),
                )),
                const SizedBox(height: 7),
                SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
                  _filterChip('Todos', _TeamAttendanceFilter.all, ink, border),
                  if (_selectedType == AttendanceType.CHECK_IN) ...[
                    _filterChip('A tiempo', _TeamAttendanceFilter.onTime, ink, border),
                    _filterChip('Tardanza', _TeamAttendanceFilter.late, ink, border),
                  ] else ...[
                    _filterChip('Salidas', _TeamAttendanceFilter.registered, ink, border),
                    _filterChip('Pendientes', _TeamAttendanceFilter.pending, ink, border),
                  ],
                ])),
                const SizedBox(height: 16),
                if (_isLoading)
                  const Padding(padding: EdgeInsets.all(36), child: Center(child: CircularProgressIndicator(color: Color(0xFF005653))))
                else if (_users.isEmpty)
                  Padding(padding: const EdgeInsets.all(24), child: Text('No se pudo cargar el equipo. Desliza hacia abajo para volver a intentar.', textAlign: TextAlign.center, style: TextStyle(color: muted)))
                else if (rows.isEmpty)
                  Padding(padding: const EdgeInsets.all(24), child: Text('No hay colaboradores que coincidan con estos filtros.', textAlign: TextAlign.center, style: TextStyle(color: muted)))
                else ...[
                  for (final shift in AttendanceShift.values)
                    if (rows.any((row) => row.shift == shift)) ...[
                      _sectionHeading(shift, ink: ink, muted: muted),
                      const SizedBox(height: 8),
                      for (final row in rows.where((row) => row.shift == shift)) ...[
                        _attendanceRow(row, surface: surface, border: border, ink: ink, muted: muted),
                        const SizedBox(height: 7),
                      ],
                      const SizedBox(height: 8),
                    ],
                ],
              ])),
            ),
          )),
        ]),
      ),
    );
  }

  Widget _typeSelector(Color ink, Color border) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    const teal = Color(0xFF005653);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF202B2F) : const Color(0xFFF0F3F2),
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(28),
      ),
      child: Row(children: [
        _typeButton('Entrada', AttendanceType.CHECK_IN, ink, teal),
        _typeButton('Salida', AttendanceType.CHECK_OUT, ink, teal),
      ]),
    );
  }

  Widget _typeButton(String label, AttendanceType type, Color ink, Color teal) {
    final selected = _selectedType == type;
    return Expanded(child: InkWell(
      onTap: () => setState(() {
        _selectedType = type;
        _filter = _TeamAttendanceFilter.all;
      }),
      borderRadius: BorderRadius.circular(24),
      child: Container(
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: selected ? teal : Colors.transparent, borderRadius: BorderRadius.circular(24)),
        child: Text(label, style: TextStyle(color: selected ? Colors.white : ink, fontSize: 12, fontWeight: FontWeight.w700)),
      ),
    ));
  }

  Widget _filterChip(String label, _TeamAttendanceFilter filter, Color ink, Color border) {
    final selected = _filter == filter;
    return Padding(
      padding: const EdgeInsets.only(right: 5),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => setState(() => _filter = filter),
        labelStyle: TextStyle(color: selected ? Colors.white : ink, fontSize: 10, fontWeight: FontWeight.w600),
        backgroundColor: ThemeService.cardBg(context),
        selectedColor: const Color(0xFF005653),
        side: BorderSide(color: selected ? const Color(0xFF005653) : border),
        showCheckmark: false,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: const VisualDensity(horizontal: -3, vertical: -3),
        padding: const EdgeInsets.symmetric(horizontal: 2),
      ),
    );
  }

  Widget _sectionHeading(AttendanceShift shift, {required Color ink, required Color muted}) {
    return Row(children: [
      Expanded(child: Text('Turno ${shift.label}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontSize: 12, fontWeight: FontWeight.w700))),
    ]);
  }

  Widget _attendanceRow(_TeamAttendanceRow row, {required Color surface, required Color border, required Color ink, required Color muted}) {
    final late = row.entry?.status == AttendanceStatus.LATE;
    final timeRecord = row.attendance;
    final time = timeRecord == null
        ? '--:--'
        : '${timeRecord.timestamp.hour.toString().padLeft(2, '0')}:${timeRecord.timestamp.minute.toString().padLeft(2, '0')}';
    final statusLabel = row.isPending
        ? 'Pendiente'
        : _selectedType == AttendanceType.CHECK_OUT
            ? 'Registrada'
            : late
                ? 'Tardanza'
                : 'A tiempo';
    final statusColor = row.isPending
        ? const Color(0xFFB42318)
        : _selectedType == AttendanceType.CHECK_OUT
            ? const Color(0xFF087443)
            : late
                ? const Color(0xFFB9382D)
                : const Color(0xFF087443);
    final badgeBg = row.isPending
        ? const Color(0xFFFFD9D6)
        : _selectedType == AttendanceType.CHECK_OUT
            ? const Color(0xFFD3F4E3)
            : late
                ? const Color(0xFFFFD9D1)
                : const Color(0xFFD3F4E3);
    final initials = _initials(row.user.fullName);
    final avatarColor = row.isPending ? const Color(0xFFFFD9D6) : const Color(0xFF0E6868);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: surface, border: Border.all(color: border), borderRadius: BorderRadius.circular(17)),
      child: Row(children: [
        Container(width: 28, height: 28, decoration: BoxDecoration(color: row.user.photoUrl?.isNotEmpty == true ? Colors.transparent : avatarColor, shape: BoxShape.circle), child: ClipOval(child: row.user.photoUrl?.isNotEmpty == true
            ? AppCachedAvatar(imageUrl: row.user.photoUrl, name: row.user.fullName, size: 28, borderRadius: BorderRadius.circular(14))
            : Center(child: Text(initials, style: TextStyle(color: row.isPending ? const Color(0xFFB42318) : Colors.white, fontSize: 9, fontWeight: FontWeight.w800))))),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(row.user.fullName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontSize: 11, fontWeight: FontWeight.w700)),
          if (row.user.officeLocation != null)
            Text(row.user.officeLocation!, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: muted, fontSize: 10)),
        ])),
        const SizedBox(width: 6),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(time, style: TextStyle(color: row.isPending ? muted : ink, fontSize: 10, fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()])),
          const SizedBox(height: 3),
          Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3), decoration: BoxDecoration(color: badgeBg, borderRadius: BorderRadius.circular(12)), child: Text(statusLabel, style: TextStyle(color: statusColor, fontSize: 8, fontWeight: FontWeight.w600))),
        ]),
      ]),
    );
  }

  String _initials(String fullName) {
    final parts = fullName.trim().split(RegExp(r'\s+')).where((part) => part.isNotEmpty).toList();
    if (parts.isEmpty) return 'U';
    if (parts.length > 1) return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
    return parts.first.substring(0, parts.first.length > 1 ? 2 : 1).toUpperCase();
  }

  String _monthAbbreviation(int month) => const [
        'ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'
      ][month - 1];
}

class _TeamAttendanceRow {
  final UserModel user;
  final AttendanceShift shift;
  final AttendanceModel? entry;
  final AttendanceModel? attendance;
  final bool isPending;

  const _TeamAttendanceRow({
    required this.user,
    required this.shift,
    required this.entry,
    required this.attendance,
    required this.isPending,
  });
}
