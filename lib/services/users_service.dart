import '../config/api_config.dart';
import '../models/user_model.dart';
import 'api_client.dart';
import 'storage_service.dart';

class OfficeOption {
  const OfficeOption({
    required this.id,
    required this.code,
    required this.name,
    this.city,
    this.address,
  });

  final String id;
  final String code;
  final String name;
  final String? city;
  final String? address;

  factory OfficeOption.fromJson(Map<String, dynamic> json) {
    return OfficeOption(
      id: json['id']?.toString() ?? '',
      code: json['code']?.toString() ?? '',
      name: json['name']?.toString().trim() ?? '',
      city: json['city']?.toString().trim(),
      address: json['address']?.toString().trim(),
    );
  }
}

class UsersService {
  // Obtener catálogo real de oficinas institucionales desde el backend
  static Future<List<OfficeOption>> getOffices() async {
    final response = await ApiClient.get(ApiConfig.usersOffices);
    final List<dynamic> rawList;
    if (response is List) {
      rawList = response;
    } else if (response is Map<String, dynamic>) {
      final nested = response['offices'] ?? response['data'] ?? response['items'];
      rawList = nested is List ? nested : const [];
    } else {
      rawList = const [];
    }
    return rawList
        .whereType<Map<String, dynamic>>()
        .map(OfficeOption.fromJson)
        .where((o) => o.name.isNotEmpty)
        .toList();
  }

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

  // Actualizar datos de cualquier colaborador (ADMIN o SUPERVISOR)
  static Future<UserModel> updateUser(String id, Map<String, dynamic> data) async {
    final response = await ApiClient.patch(
      ApiConfig.userById(id),
      body: data,
    );
    return UserModel.fromJson(response as Map<String, dynamic>);
  }

  // Actualizar perfil del usuario conectado
  static Future<UserModel> updateProfile(Map<String, dynamic> data) async {
    final response = await ApiClient.patch(ApiConfig.usersMe, body: data);
    var user = UserModel.fromJson(response as Map<String, dynamic>);
    final cachedUser = StorageService.currentUser;
    if (cachedUser != null && cachedUser.id == user.id) {
      user = user.copyWith(
        gender: user.gender ??
            (data['gender']?.toString().toUpperCase()) ??
            cachedUser.gender,
        officeLocation: user.officeLocation ??
            (data['office_location']?.toString().trim()) ??
            cachedUser.officeLocation,
        workModality: user.workModality ??
            (data['work_modality']?.toString().trim()) ??
            cachedUser.workModality,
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
