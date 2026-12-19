import 'dart:convert';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/user_model.dart';
import '../models/office_catalog.dart';

class StorageService {
  static const String _keyToken = 'auth_token';
  static const String _keyUserData = 'auth_user_data';
  static const String _keyDeviceId = 'unique_device_id_v1';
  static const String _keySavedEmail = 'auth_saved_email';
  static const String _keySavedPassword = 'auth_saved_password';

  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();
  static final Map<String, String> _memorySecureFallback = <String, String>{};

  static bool get _isUnitTest =>
      !kIsWeb && Platform.environment['FLUTTER_TEST'] == 'true';

  static Future<String?> _readSecure(String key) async {
    if (_isUnitTest) return _memorySecureFallback[key];
    try {
      return await _secureStorage
          .read(key: key)
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      return _memorySecureFallback[key];
    }
  }

  static Future<void> _writeSecure(String key, String value) async {
    if (_isUnitTest) {
      _memorySecureFallback[key] = value;
      return;
    }
    try {
      await _secureStorage
          .write(key: key, value: value)
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      _memorySecureFallback[key] = value;
    }
  }

  static Future<void> _deleteSecure(String key) async {
    _memorySecureFallback.remove(key);
    if (_isUnitTest) return;
    try {
      await _secureStorage
          .delete(key: key)
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      // Ignored if secure storage is unavailable in current browser/test context
    }
  }

  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  /// Obtiene o genera un identificador único persistente para este celular (Anti-Préstamo)
  static Future<String> getOrCreateDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    var deviceId = prefs.getString(_keyDeviceId);
    if (deviceId == null || deviceId.isEmpty) {
      final now = DateTime.now().millisecondsSinceEpoch;
      final rand = (now ^ 0x5DEECE66D).abs().toRadixString(16);
      deviceId = 'device_${now}_$rand';
      await prefs.setString(_keyDeviceId, deviceId);
    }
    return deviceId;
  }

  static String? _cachedToken;
  static String? get tokenSync => _cachedToken;
  static UserModel? get currentUser => currentUserNotifier.value;
  static final ValueNotifier<UserModel?> currentUserNotifier = ValueNotifier<UserModel?>(null);
  static final ValueNotifier<bool> isAuthenticatedNotifier = ValueNotifier<bool>(false);

  static bool get hasSession =>
      currentUserNotifier.value != null &&
      _cachedToken != null &&
      _cachedToken!.isNotEmpty;

  // Migrate the old profile-only preferences into the shared session.
  static Future<UserModel> _storeUser(SharedPreferences prefs, UserModel user) async {
    final areaKey = 'office_location_${user.id}';
    final modalityKey = 'office_modality_${user.id}';
    final area = user.officeLocation ?? officeCode(prefs.get(areaKey));
    final modality = user.workModality ?? modalityName(prefs.get(modalityKey));
    final merged = area == user.officeLocation && modality == user.workModality
        ? user
        : user.copyWith(officeLocation: area, workModality: modality);
    await prefs.setString(_keyUserData, jsonEncode(merged.toJson()));
    if (area != null) {
      await prefs.setString(areaKey, area);
    } else if (prefs.containsKey(areaKey)) {
      await prefs.remove(areaKey);
    }
    if (modality != null) {
      await prefs.setString(modalityKey, modality);
    } else if (prefs.containsKey(modalityKey)) {
      await prefs.remove(modalityKey);
    }
    return merged;
  }

  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_keySavedPassword)) {
      await prefs.remove(_keySavedPassword);
    }
    var token = await _readSecure(_keyToken);
    final legacyToken = prefs.getString(_keyToken);
    if ((token == null || token.isEmpty) &&
        legacyToken != null &&
        legacyToken.isNotEmpty) {
      token = legacyToken;
      await _writeSecure(_keyToken, legacyToken);
    }
    if (prefs.containsKey(_keyToken)) {
      await prefs.remove(_keyToken);
    }
    final userJson = prefs.getString(_keyUserData);
    _cachedToken = token;

    if (userJson != null && userJson.isNotEmpty) {
      try {
        final map = jsonDecode(userJson) as Map<String, dynamic>;
        final user = await _storeUser(prefs, UserModel.fromJson(map));
        currentUserNotifier.value = user;
        isAuthenticatedNotifier.value = (token != null && token.isNotEmpty);
      } catch (e) {
        debugPrint('Error decodificando usuario en caché: $e');
        if (token != null && token.isNotEmpty) {
          currentUserNotifier.value = _extractUserFromJwt(token);
          isAuthenticatedNotifier.value = true;
        }
      }
    } else if (token != null && token.isNotEmpty) {
      currentUserNotifier.value = _extractUserFromJwt(token);
      isAuthenticatedNotifier.value = true;
    } else {
      currentUserNotifier.value = null;
      isAuthenticatedNotifier.value = false;
    }
  }

  /// Extrae un usuario de contingencia desde el payload del token JWT si los datos de disco fallan
  static UserModel? _extractUserFromJwt(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      var normalized = base64Url.normalize(parts[1]);
      final payloadString = utf8.decode(base64Url.decode(normalized));
      final map = jsonDecode(payloadString) as Map<String, dynamic>;
      final sub = map['sub']?.toString() ?? '';
      final email = map['email']?.toString() ?? '';
      final role = UserRole.tryParse(map['role']?.toString());
      final fullName = map['full_name']?.toString() ?? map['name']?.toString() ?? (email.isNotEmpty ? email.split('@').first : 'Usuario');
      if (sub.isNotEmpty) {
        return UserModel(
          id: sub,
          email: email,
          fullName: fullName,
          role: role,
        );
      }
    } catch (_) {}
    return null;
  }

  static Future<String?> getToken() async {
    if (_cachedToken != null && _cachedToken!.isNotEmpty) {
      return _cachedToken;
    }
    var token = await _readSecure(_keyToken);
    if (token == null || token.isEmpty) {
      final prefs = await SharedPreferences.getInstance();
      final legacyToken = prefs.getString(_keyToken);
      if (legacyToken != null && legacyToken.isNotEmpty) {
        token = legacyToken;
        await _writeSecure(_keyToken, legacyToken);
        await prefs.remove(_keyToken);
      }
    }
    _cachedToken = token;
    return _cachedToken;
  }

  static Future<void> updateToken(String newToken) async {
    _cachedToken = newToken;
    await _writeSecure(_keyToken, newToken);
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_keyToken)) {
      await prefs.remove(_keyToken);
    }
  }

  static Future<Map<String, String>?> getSavedCredentials() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_keySavedPassword)) {
      await prefs.remove(_keySavedPassword);
    }
    return null;
  }

  static Future<void> saveSession({
    required String token,
    required UserModel user,
    String? email,
    String? password,
  }) async {
    _cachedToken = token;
    await _writeSecure(_keyToken, token);
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_keyToken)) {
      await prefs.remove(_keyToken);
    }
    user = await _storeUser(prefs, user);

    if (email != null && email.isNotEmpty) {
      await prefs.setString(_keySavedEmail, email.trim().toLowerCase());
    }
    // Por seguridad y privacidad, nunca se persiste la contraseña en texto plano.
    if (prefs.containsKey(_keySavedPassword)) {
      await prefs.remove(_keySavedPassword);
    }

    currentUserNotifier.value = user;
    isAuthenticatedNotifier.value = true;
  }

  static Future<void> updateCurrentUser(UserModel user) async {
    final prefs = await SharedPreferences.getInstance();
    user = await _storeUser(prefs, user);
    currentUserNotifier.value = user;
  }

  /// Limpia la sesión SOLO cuando se cierra sesión voluntariamente o el backend rechaza definitivamente las credenciales
  static Future<void> clearSession() async {
    _cachedToken = null;
    currentUserNotifier.value = null;
    isAuthenticatedNotifier.value = false;

    await _deleteSecure(_keyToken);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyToken);
    await prefs.remove(_keyUserData);
    await prefs.remove(_keySavedEmail);
    await prefs.remove(_keySavedPassword);
  }
}
