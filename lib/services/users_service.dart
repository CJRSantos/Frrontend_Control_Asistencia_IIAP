import '../config/api_config.dart';
import '../models/user_model.dart';
import '../models/office_catalog.dart';
import 'api_client.dart';
import 'storage_service.dart';

class UsersService {
  static Future<List<UserModel>> findAll() async {
    final response = await ApiClient.get(ApiConfig.usersAll);
    if (response is List) {
      return response.map((item) => UserModel.fromJson(item as Map<String, dynamic>)).toList();
    }
    throw const FormatException('Respuesta de usuarios no válida.');
  }

  // Listar supervisores activos y cupos (Solo ADMIN)
  static Future<Map<String, dynamic>> getSupervisors() async {
    final response = await ApiClient.get(ApiConfig.usersSupervisors);
    return response as Map<String, dynamic>;
  }

  // Revocar cargo de supervisor (Solo ADMIN)
  static Future<Map<String, dynamic>> revokeSupervisor(String id) async {
    final response = await ApiClient.delete(ApiConfig.userRevokeSupervisor(id));
    return response as Map<String, dynamic>;
  }

  // El backend valida qué roles puede asignar el operador.
  static Future<UserModel> assignRole(String id, UserRole role) async {
    final response = await ApiClient.patch(
      ApiConfig.userRole(id),
      body: {'role': role == UserRole.USER ? 'EMPLOYEE' : role.name},
    );
    final result = response as Map<String, dynamic>;
    final user = result['user'];
    return UserModel.fromJson(user is Map<String, dynamic> ? user : result);
  }

  // Eliminar usuario de la institución (Solo ADMIN)
  static Future<void> deleteUser(String id) async {
    await ApiClient.delete(ApiConfig.userById(id));
  }

  // Desvincular celular del usuario para permitir registro en un nuevo equipo (Solo ADMIN)
  static Future<void> unbindDevice(String id) async {
    await ApiClient.delete(ApiConfig.userDevice(id));
  }

  static Map<String, dynamic> _validatedFields(Map<String, dynamic> data) {
    data = Map.of(data);
    for (final field in ['office_location', 'work_modality', 'position', 'gender']) {
      if (!data.containsKey(field)) continue;
      final value = switch (field) {
        'office_location' => officeCode(data[field]),
        'work_modality' => modalityName(data[field]),
        _ => selectionValue(data[field]),
      };
      if (value == null) throw ArgumentError('Selección inválida para $field.');
      data[field] = value;
    }
    return data;
  }

  // Actualizar datos de cualquier colaborador (ADMIN o SUPERVISOR)
  static Future<UserModel> updateUser(String id, Map<String, dynamic> data) async {
    final response = await ApiClient.patch(
      ApiConfig.userById(id),
      body: _validatedFields(data),
    );
    return UserModel.fromJson(response as Map<String, dynamic>);
  }

  // Actualizar perfil del usuario conectado
  static Future<UserModel> updateProfile(Map<String, dynamic> data) async {
    data = _validatedFields(data);
    final response = await ApiClient.patch(ApiConfig.usersMe, body: data);
    var user = UserModel.fromJson(response as Map<String, dynamic>);
    final cachedUser = StorageService.currentUser;
    if (cachedUser != null && cachedUser.id == user.id) {
      user = user.copyWith(
        gender: user.gender ??
            (data['gender']?.toString().toUpperCase()) ??
            cachedUser.gender,
        officeLocation: officeCode(data['office_location']) ??
            user.officeLocation ?? cachedUser.officeLocation,
        workModality: modalityName(data['work_modality']) ??
            user.workModality ?? cachedUser.workModality,
        appTheme: user.appTheme ??
            (data['app_theme']?.toString().trim().toLowerCase()) ??
            cachedUser.appTheme,
        appThemeMode: user.appThemeMode ??
            (data['app_theme_mode']?.toString().trim().toLowerCase()) ??
            cachedUser.appThemeMode,
        photoUrl: (user.photoUrl != null && user.photoUrl!.trim().isNotEmpty)
            ? user.photoUrl
            : cachedUser.photoUrl,
      );
    }
    await StorageService.updateCurrentUser(user);
    return user;
  }

  // Subir foto de perfil en Base64
  static Future<String> uploadPhotoBase64(String base64Image, {bool updateStorage = true}) async {
    final response = await ApiClient.post(
      ApiConfig.uploadPhotoBase64,
      body: {'image_base64': base64Image},
      timeout: const Duration(seconds: 60),
    );
    final photoUrl = response['photo_url']?.toString() ?? '';
    final currentUser = StorageService.currentUserNotifier.value;
    if (updateStorage && currentUser != null && photoUrl.isNotEmpty) {
      await StorageService.updateCurrentUser(currentUser.copyWith(photoUrl: photoUrl));
    }
    return photoUrl;
  }
}
