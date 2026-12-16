import '../utils/normalize_search.dart';
import 'user_model.dart';

enum DailyStatus {
  present('Presente'),
  lateArrival('Tardanza'),
  pending('Pendiente');

  const DailyStatus(this.label);
  final String label;
}

class DailyEntry {
  final UserModel person;
  final DateTime? checkIn;
  final DailyStatus status;
  final String site;
  final String searchKey;

  DailyEntry._(this.person, this.checkIn, this.status, this.site)
      : searchKey =
            normalizeSearch('${person.fullName} $site ${person.office}');

  factory DailyEntry.fromJson(Map<String, dynamic> json) {
    final person = UserModel.fromJson(json);
    final raw = json['check_in'] as String?;
    final time = raw == null ? null : DateTime.parse(raw).toUtc();
    final status = switch ((time, json['status'])) {
      (null, null) => DailyStatus.pending,
      (DateTime(), 'LATE') => DailyStatus.lateArrival,
      (DateTime(), 'ON_TIME' || 'RECORDED') => DailyStatus.present,
      _ => throw const FormatException('Entrada de asistencia incompleta.'),
    };
    final location = [person.officeLocation, person.workModality, person.office]
        .whereType<String>()
        .where((value) => value.trim().isNotEmpty)
        .firstOrNull;
    return DailyEntry._(person, time, status, location ?? 'Sin sede');
  }

  String get hour {
    final peru = checkIn?.subtract(const Duration(hours: 5));
    if (peru == null) return '--:--';
    return '${peru.hour.toString().padLeft(2, '0')}:${peru.minute.toString().padLeft(2, '0')}';
  }
}

class DailyRoster {
  final String workDate;
  final List<DailyEntry> entries;
  DailyRoster._(this.workDate, this.entries);

  static String peruDate(DateTime instant) => instant
      .toUtc()
      .subtract(const Duration(hours: 5))
      .toIso8601String()
      .substring(0, 10);

  factory DailyRoster.fromHistory(Iterable<UserModel> users,
      Iterable<Map<String, dynamic>> records, DateTime now) {
    final today = peruDate(now);
    final first = <String, ({DateTime time, String status})>{};
    for (final record in records) {
      if (record['type'] != 'CHECK_IN' || record['deleted_at'] != null) {
        continue;
      }
      final date = record['work_date'];
      if (date != null && date != today) continue;
      final time = DateTime.parse(record['timestamp'] as String).toUtc();
      if (date == null && peruDate(time) != today) continue;
      final id = (record['user_id'] ?? record['user']?['id']).toString();
      if (first[id] == null || time.isBefore(first[id]!.time)) {
        first[id] = (time: time, status: record['status'] as String);
      }
    }
    return DailyRoster.fromJson({
      'work_date': today,
      'people': [
        for (final user in users)
          {
            ...user.toJson(),
            'check_in': first[user.id]?.time.toIso8601String(),
            'status': first[user.id]?.status,
          },
      ],
    });
  }

  factory DailyRoster.fromJson(Map<String, dynamic> json) {
    final entries = (json['people'] as List)
        .map((item) => DailyEntry.fromJson(item as Map<String, dynamic>))
        .toList();
    entries.sort((a, b) {
      if (a.checkIn == null && b.checkIn != null) return 1;
      if (b.checkIn == null && a.checkIn != null) return -1;
      final order = a.checkIn?.compareTo(b.checkIn!) ?? 0;
      return order != 0
          ? order
          : a.person.fullName.compareTo(b.person.fullName);
    });
    return DailyRoster._(json['work_date'] as String, entries);
  }
}
