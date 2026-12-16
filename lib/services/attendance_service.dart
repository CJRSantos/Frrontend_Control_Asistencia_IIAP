import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';
import '../models/attendance_model.dart';
import '../models/daily_roster.dart';
import '../models/user_model.dart';
import 'users_service.dart';
import '../models/qr_model.dart';
import 'api_client.dart';

class AttendanceService {
  // 1. Generar nuevo QR de asistencia (Admin o Supervisor)
  static Future<QrGeneratedResponse> generateAttendanceQr() async {
    final response = await ApiClient.post(ApiConfig.attendanceGenerateQr);
    return QrGeneratedResponse.fromJson(response as Map<String, dynamic>);
  }

  // 1.1 Obtener o refrescar el QR de asistencia activo
  static Future<QrGeneratedResponse> getActiveAttendanceQr() async {
    final response = await ApiClient.get(ApiConfig.attendanceActiveQr);
    return QrGeneratedResponse.fromJson(response as Map<String, dynamic>);
  }

  // 2. Generar QR para designar Supervisor (Solo ADMIN)
  static Future<QrGeneratedResponse> generateSupervisorQr() async {
    final response = await ApiClient.post(ApiConfig.attendanceGenerateSupervisorQr);
    return QrGeneratedResponse.fromJson(response as Map<String, dynamic>);
  }

  // 2.1 Generar QR para designar roles jerárquicos (ADMIN, ADMIN_EVENTO, GESTOR_EVENTO, etc.)
  static Future<Map<String, dynamic>> generateAssignmentQr({
    required String targetRole,
    String? targetEventId,
  }) async {
    final body = <String, dynamic>{
      'target_role': targetRole,
    };
    if (targetEventId != null && targetEventId.isNotEmpty) {
      body['target_event_id'] = targetEventId;
    }
    final response = await ApiClient.post(
      ApiConfig.attendanceGenerateAssignmentQr,
      body: body,
    );
    return response as Map<String, dynamic>;
  }

  // 2.2 Escanear QR de asignación de rol o gestor de evento
  static Future<Map<String, dynamic>> scanAssignmentQr(String qrCode) async {
    final response = await ApiClient.post(
      ApiConfig.attendanceScanAssignmentQr,
      body: {'qr_code': qrCode.trim()},
    );
    return response as Map<String, dynamic>;
  }

  // 3. Escaneo de QR de Asistencia para registrar Entrada o Salida
  static Future<AttendanceScanResult> scanAttendanceQr({
    required String qrCode,
    double? latitude,
    double? longitude,
    String? deviceId,
    AttendanceType? type,
    AttendanceShift? shift,
  }) async {
    final body = <String, dynamic>{
      'qr_code': qrCode.trim(),
    };
    if (latitude != null) body['latitude'] = latitude;
    if (longitude != null) body['longitude'] = longitude;
    if (deviceId != null) body['device_id'] = deviceId;
    if (type != null) body['type'] = type.name;
    if (shift != null) body['shift'] = shift.name;

    final response = await ApiClient.post(ApiConfig.attendanceScanQr, body: body);
    return AttendanceScanResult.fromJson(response as Map<String, dynamic>);
  }

  // 4. Escaneo de QR para ascender a Supervisor
  static Future<Map<String, dynamic>> scanSupervisorQr(String qrCode) async {
    final response = await ApiClient.post(
      ApiConfig.attendanceScanSupervisorQr,
      body: {'qr_code': qrCode.trim()},
    );
    return response as Map<String, dynamic>;
  }

  static const String _keyCachedToday = 'cached_today_attendance_records_v1';
  static const String _keyCachedMy = 'cached_my_attendance_records_v1';
  static const String _keyCachedAll = 'cached_all_attendance_records_v1';

  static SharedPreferences? _prefs;
  static List<AttendanceModel> _cachedTodayRecords = [];
  static List<AttendanceModel> _cachedMyRecords = [];
  static List<AttendanceModel> _cachedAllRecords = [];

  /// Inicializa los datos cacheados en memoria al arrancar la app para respuesta instantánea (0 ms)
  static Future<void> init() async {
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      _prefs = prefs;

      final todayStr = prefs.getString(_keyCachedToday);
      if (todayStr != null && todayStr.isNotEmpty) {
        final list = jsonDecode(todayStr) as List;
        _cachedTodayRecords = list
            .whereType<Map<String, dynamic>>()
            .map((e) => AttendanceModel.fromJson(e))
            .toList();
      }

      final myStr = prefs.getString(_keyCachedMy);
      if (myStr != null && myStr.isNotEmpty) {
        final list = jsonDecode(myStr) as List;
        _cachedMyRecords = list
            .whereType<Map<String, dynamic>>()
            .map((e) => AttendanceModel.fromJson(e))
            .toList();
      }

      final allStr = prefs.getString(_keyCachedAll);
      if (allStr != null && allStr.isNotEmpty) {
        final list = jsonDecode(allStr) as List;
        _cachedAllRecords = list
            .whereType<Map<String, dynamic>>()
            .map((e) => AttendanceModel.fromJson(e))
            .toList();
      }
    } catch (e) {
      debugPrint('AttendanceService.init error cargando caché local: $e');
    }
  }

  static List<AttendanceModel> getCachedTodayRecords() => List.unmodifiable(_cachedTodayRecords);
  static List<AttendanceModel> getCachedMyRecords() => List.unmodifiable(_cachedMyRecords);
  static List<AttendanceModel> getCachedAllRecords() => List.unmodifiable(_cachedAllRecords);

  // 5. Historial de asistencias del usuario conectado (Offline-First)
  static Future<List<AttendanceModel>> getMyRecords() async {
    try {
      final response = await ApiClient.get(ApiConfig.attendanceMyRecords);
      if (response is List) {
        final list = response.map((item) => AttendanceModel.fromJson(item as Map<String, dynamic>)).toList();
        final bool changed = list.length != _cachedMyRecords.length ||
            (_cachedMyRecords.isNotEmpty && list.isNotEmpty && _cachedMyRecords.first.id != list.first.id);
        _cachedMyRecords = list;
        if (changed) {
          try {
            final prefs = _prefs ?? await SharedPreferences.getInstance();
            _prefs = prefs;
            await prefs.setString(_keyCachedMy, jsonEncode(list.map((e) => e.toJson()).toList()));
          } catch (_) {}
        }
        return list;
      }
    } catch (e) {
      debugPrint('getMyRecords fallback a caché local offline: $e');
    }
    return _cachedMyRecords;
  }

  // 6. Asistencias de hoy del usuario conectado (Offline-First)
  static Future<List<AttendanceModel>> getTodayRecords() async {
    try {
      final response = await ApiClient.get(ApiConfig.attendanceToday);
      if (response is List) {
        final list = response.map((item) => AttendanceModel.fromJson(item as Map<String, dynamic>)).toList();
        final bool changed = list.length != _cachedTodayRecords.length ||
            (_cachedTodayRecords.isNotEmpty && list.isNotEmpty && _cachedTodayRecords.first.id != list.first.id);
        _cachedTodayRecords = list;
        if (changed) {
          try {
            final prefs = _prefs ?? await SharedPreferences.getInstance();
            _prefs = prefs;
            await prefs.setString(_keyCachedToday, jsonEncode(list.map((e) => e.toJson()).toList()));
          } catch (_) {}
        }
        return list;
      }
    } catch (e) {
      debugPrint('getTodayRecords fallback a caché local offline: $e');
    }
    return _cachedTodayRecords;
  }

  // 7. Todas las asistencias registradas en la institucion (Admin y Supervisores) (Offline-First)
  static Future<List<AttendanceModel>> getAllRecords() async {
    try {
      final response = await ApiClient.get(ApiConfig.attendanceAll);
      if (response is List) {
        final list = response.map((item) => AttendanceModel.fromJson(item as Map<String, dynamic>)).toList();
        final bool changed = list.length != _cachedAllRecords.length ||
            (_cachedAllRecords.isNotEmpty && list.isNotEmpty && _cachedAllRecords.first.id != list.first.id);
        _cachedAllRecords = list;
        if (changed) {
          try {
            final prefs = _prefs ?? await SharedPreferences.getInstance();
            _prefs = prefs;
            await prefs.setString(_keyCachedAll, jsonEncode(list.map((e) => e.toJson()).toList()));
          } catch (_) {}
        }
        return list;
      }
    } catch (e) {
      debugPrint('getAllRecords fallback a caché local offline: $e');
    }
    return _cachedAllRecords;
  }

  /// Descarga el total actual del servidor y falla explícitamente si no puede confirmarlo.
  /// Úsalo en pantallas que presentan un contador oficial del archivo.
  static Future<List<AttendanceModel>> refreshAllRecordsFromServer() async {
    final response = await ApiClient.get(ApiConfig.attendanceAll);
    if (response is! List) {
      throw const FormatException('La respuesta del historial no es una lista.');
    }
    final list = response
        .map((item) => AttendanceModel.fromJson(item as Map<String, dynamic>))
        .toList();
    _cachedAllRecords = list;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      _prefs = prefs;
      await prefs.setString(
        _keyCachedAll,
        jsonEncode(list.map((record) => record.toJson()).toList()),
      );
    } catch (_) {}
    return list;
  }

  static String? _missingRosterUrl;
  static DateTime? _retryRosterAt;

  static Future<DailyRoster> getDailyRoster() async {
    final url = ApiConfig.attendanceRoster;
    if (_missingRosterUrl != url ||
        _retryRosterAt == null ||
        !DateTime.now().isBefore(_retryRosterAt!)) {
      try {
        final data = await ApiClient.get(url);
        _missingRosterUrl = null;
        return DailyRoster.fromJson(data as Map<String, dynamic>);
      } on ApiException catch (error) {
        if (error.statusCode != 404) rethrow;
        _missingRosterUrl = url;
        _retryRosterAt = DateTime.now().add(const Duration(minutes: 5));
      }
    }

    // Servidores anteriores a daily-roster. Ambas consultas deben tener éxito:
    // una caché vacía convertiría una falla de red en ausencias ficticias.
    final users = await UsersService.findAll();
    final records = await ApiClient.get(ApiConfig.attendanceAll) as List;
    return DailyRoster.fromHistory(
      users.where((u) => u.isActive &&
          (u.role == UserRole.USER || u.role == UserRole.SUPERVISOR)),
      records.cast<Map<String, dynamic>>(),
      DateTime.now(),
    );
  }
}
