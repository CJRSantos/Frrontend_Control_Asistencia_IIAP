// ignore_for_file: constant_identifier_names

import 'office_catalog.dart';

enum UserRole {
  SUPERADMIN,
  ADMIN,
  ADMIN_EVENTO,
  GESTOR_EVENTO,
  SUPERVISOR,
  USER;

  static UserRole fromString(String? role) => tryParse(role) ?? UserRole.USER;

  static UserRole? tryParse(String? role) {
    switch (role?.trim().toUpperCase()) {
      case 'SUPERADMIN':
        return UserRole.SUPERADMIN;
      case 'ADMIN':
      case 'ADMIN_IIAP':
        return UserRole.ADMIN;
      case 'ADMIN_EVENTO':
      case 'ADMIN_E':
        return UserRole.ADMIN_EVENTO;
      case 'GESTOR_EVENTO':
      case 'GESTOR_E':
        return UserRole.GESTOR_EVENTO;
      case 'SUPERVISOR':
        return UserRole.SUPERVISOR;
      case 'USER':
      case 'EMPLOYEE':
      case 'PARTICIPANTE':
        return UserRole.USER;
      default:
        return null;
    }
  }

  String get displayName {
    switch (this) {
      case UserRole.SUPERADMIN:
        return 'Super Admin';
      case UserRole.ADMIN:
        return 'Admin IIAP';
      case UserRole.ADMIN_EVENTO:
        return 'Admin Evento';
      case UserRole.GESTOR_EVENTO:
        return 'Gestor Evento';
      case UserRole.SUPERVISOR:
        return 'Supervisor';
      case UserRole.USER:
        return 'Usuario';
    }
  }
}

class UserModel {
  final String id;
  final String email;
  final String fullName;
  final UserRole? assignedRole;

  // Keep the existing least-privilege fallback out of the assignment form.
  UserRole get role => assignedRole ?? UserRole.USER;
  final String? position;
  final String? officeLocation;
  final String? workModality;
  final String? appTheme;
  final String? appThemeMode;
  final String? documentNumber;
  final String? phoneNumber;
  final String? gender;
  final String? photoUrl;
  final bool isVerified;
  final bool isActive;
  final DateTime? createdAt;
  final bool customScheduleEnabled;
  final String? customCheckIn;
  final String? customCheckOut;
  final int customToleranceMinutes;
  final String? primaryDeviceId;

  UserModel({
    required this.id,
    required this.email,
    required this.fullName,
    required UserRole? role,
    String? position,
    String? officeLocation,
    String? workModality,
    this.appTheme,
    this.appThemeMode,
    String? documentNumber,
    String? phoneNumber,
    String? gender,
    this.photoUrl,
    this.isVerified = true,
    this.isActive = true,
    this.createdAt,
    this.customScheduleEnabled = false,
    this.customCheckIn,
    this.customCheckOut,
    this.customToleranceMinutes = 30,
    this.primaryDeviceId,
  }) : assignedRole = role,
       position = selectionValue(position),
       officeLocation = officeCode(officeLocation),
       workModality = modalityName(workModality),
       gender = selectionValue(gender)?.toUpperCase(),
       documentNumber = selectionValue(documentNumber),
       phoneNumber = selectionValue(phoneNumber);

  bool get isSuperAdmin => role == UserRole.SUPERADMIN;
  bool get isAdmin => role == UserRole.ADMIN || role == UserRole.SUPERADMIN;
  bool get isAdminEvento => role == UserRole.ADMIN_EVENTO || isAdmin;
  bool get isGestorEvento => role == UserRole.GESTOR_EVENTO || isAdminEvento;
  bool get isSupervisor => role == UserRole.SUPERVISOR;
  bool get canManageAttendanceQr => isAdmin || isSupervisor;
  bool get canConfirmEventAttendance => !isAdminEvento;
  bool get canManageEvents =>
      isAdmin || role == UserRole.ADMIN_EVENTO || role == UserRole.GESTOR_EVENTO;

  /// Primer nombre del usuario autenticado (con fallback seguro).
  String get firstName {
    final parts = fullName
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'Usuario';
    return parts.first;
  }
  String get officeSummary => [officeLocation, workModality]
      .whereType<String>().join(' · ');

  String get officeSearch => [
    officeLocation, centralOffices[officeLocation], position,
  ].whereType<String>().join(' ');

  String headerSubtitle([String? subtitle]) {
    final pos = position?.trim() ?? '';
    final label = subtitle ??
        (pos.isNotEmpty
            ? pos
            : (role == UserRole.ADMIN_EVENTO
                ? 'Admin Evento'
                : role.displayName));
    return [officeLocation, label].whereType<String>().join(' · ');
  }

  factory UserModel.fromJson(Map<String, dynamic> json) {
    final rawPos = selectionValue(json['position']);
    final cleanPos = (rawPos == 'Personal de la Institución' || rawPos == 'Sin cargo asignado') ? null : rawPos;

    final rawFullName = json['full_name']?.toString() ?? '';
    final effectiveRole = UserRole.tryParse(json['role']?.toString());

    return UserModel(
      id: json['id']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      fullName: rawFullName,
      role: effectiveRole,
      position: cleanPos,
      officeLocation: officeCode(json['office_location'] ?? json['officeLocation']),
      workModality: modalityName(json['work_modality'] ?? json['workModality']),
      appTheme: (json['app_theme'] ?? json['appTheme'])?.toString().trim().isNotEmpty == true
          ? (json['app_theme'] ?? json['appTheme']).toString().trim().toLowerCase()
          : null,
      appThemeMode: (json['app_theme_mode'] ?? json['appThemeMode'])?.toString().trim().isNotEmpty == true
          ? (json['app_theme_mode'] ?? json['appThemeMode']).toString().trim().toLowerCase()
          : null,
      documentNumber: json['document_number']?.toString(),
      phoneNumber: json['phone_number']?.toString(),
      gender: selectionValue(json['gender'])?.toUpperCase(),
      photoUrl: json['photo_url']?.toString() ??
          json['photoUrl']?.toString() ??
          json['photo']?.toString() ??
          json['user_photo']?.toString() ??
          json['avatar_url']?.toString() ??
          json['profile_photo']?.toString(),
      isVerified: json['is_verified'] == true,
      isActive: json['is_active'] != false,
      createdAt: json['created_at'] != null ? DateTime.tryParse(json['created_at'].toString()) : null,
      customScheduleEnabled: json['custom_schedule_enabled'] == true,
      customCheckIn: json['custom_check_in']?.toString() ?? '08:00',
      customCheckOut: json['custom_check_out']?.toString() ?? '17:00',
      customToleranceMinutes: (json['custom_tolerance_minutes'] as num?)?.toInt() ?? 30,
      primaryDeviceId: json['primary_device_id']?.toString() ?? json['primaryDeviceId']?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'email': email,
      'full_name': fullName,
      'role': assignedRole?.name,
      'position': position,
      if (officeLocation != null) 'office_location': officeLocation,
      if (workModality != null) 'work_modality': workModality,
      if (appTheme != null) 'app_theme': appTheme,
      if (appThemeMode != null) 'app_theme_mode': appThemeMode,
      'document_number': documentNumber,
      'phone_number': phoneNumber,
      'gender': gender,
      'photo_url': photoUrl,
      'is_verified': isVerified,
      'is_active': isActive,
      'created_at': createdAt?.toIso8601String(),
      'custom_schedule_enabled': customScheduleEnabled,
      'custom_check_in': customCheckIn,
      'custom_check_out': customCheckOut,
      'custom_tolerance_minutes': customToleranceMinutes,
      if (primaryDeviceId != null) 'primary_device_id': primaryDeviceId,
    };
  }

  UserModel copyWith({
    String? id,
    String? email,
    String? fullName,
    UserRole? role,
    String? position,
    String? officeLocation,
    String? workModality,
    String? appTheme,
    String? appThemeMode,
    String? documentNumber,
    String? phoneNumber,
    String? gender,
    String? photoUrl,
    bool? isVerified,
    bool? isActive,
    DateTime? createdAt,
    bool? customScheduleEnabled,
    String? customCheckIn,
    String? customCheckOut,
    int? customToleranceMinutes,
    String? primaryDeviceId,
  }) {
    return UserModel(
      id: id ?? this.id,
      email: email ?? this.email,
      fullName: fullName ?? this.fullName,
      role: role ?? assignedRole,
      position: position ?? this.position,
      officeLocation: officeLocation ?? this.officeLocation,
      workModality: workModality ?? this.workModality,
      appTheme: appTheme ?? this.appTheme,
      appThemeMode: appThemeMode ?? this.appThemeMode,
      documentNumber: documentNumber ?? this.documentNumber,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      gender: gender ?? this.gender,
      photoUrl: photoUrl ?? this.photoUrl,
      isVerified: isVerified ?? this.isVerified,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      customScheduleEnabled: customScheduleEnabled ?? this.customScheduleEnabled,
      customCheckIn: customCheckIn ?? this.customCheckIn,
      customCheckOut: customCheckOut ?? this.customCheckOut,
      customToleranceMinutes: customToleranceMinutes ?? this.customToleranceMinutes,
      primaryDeviceId: primaryDeviceId ?? this.primaryDeviceId,
    );
  }
}
