// ignore_for_file: constant_identifier_names

import 'package:flutter/foundation.dart';

int? _parseInt(dynamic value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

bool _parseBool(dynamic value) {
  if (value is bool) return value;
  final normalized = value?.toString().trim().toLowerCase();
  return normalized == 'true' || normalized == '1' || normalized == 'yes';
}

enum EventType {
  CAPACITACION,
  REUNION,
  INSTITUCIONAL,
  TALLER,
  CONFERENCIA,
  OTRO;

  static EventType fromString(String? value) {
    switch (value?.toUpperCase()) {
      case 'CAPACITACION':
        return EventType.CAPACITACION;
      case 'REUNION':
        return EventType.REUNION;
      case 'INSTITUCIONAL':
        return EventType.INSTITUCIONAL;
      case 'TALLER':
        return EventType.TALLER;
      case 'CONFERENCIA':
        return EventType.CONFERENCIA;
      case 'OTRO':
      default:
        return EventType.OTRO;
    }
  }

  String get displayName {
    switch (this) {
      case EventType.CAPACITACION:
        return 'Capacitación';
      case EventType.REUNION:
        return 'Reunión';
      case EventType.INSTITUCIONAL:
        return 'Institucional';
      case EventType.TALLER:
        return 'Taller';
      case EventType.CONFERENCIA:
        return 'Conferencia';
      case EventType.OTRO:
        return 'General';
    }
  }
}

enum EventModality {
  presencial('Presencial'),
  virtual('Virtual'),
  hibrido('Híbrido');

  const EventModality(this.label);
  final String label;

  static EventModality? fromString(String? value) {
    return switch (value?.trim().toLowerCase()) {
      'presencial' || 'in_person' || 'in-person' => presencial,
      'virtual' || 'online' => virtual,
      'híbrido' || 'hibrido' || 'hybrid' => hibrido,
      _ => null,
    };
  }
}

enum EventStatus {
  UPCOMING,
  ACTIVE,
  COMPLETED,
  CANCELLED;

  static EventStatus fromString(String? value) {
    switch (value?.toUpperCase()) {
      case 'ACTIVE':
      case 'EN_CURSO':
        return EventStatus.ACTIVE;
      case 'COMPLETED':
      case 'FINALIZADO':
        return EventStatus.COMPLETED;
      case 'CANCELLED':
      case 'CANCELADO':
        return EventStatus.CANCELLED;
      case 'UPCOMING':
      case 'PROGRAMADO':
      default:
        return EventStatus.UPCOMING;
    }
  }

  String get displayName {
    switch (this) {
      case EventStatus.UPCOMING:
        return 'Próximo';
      case EventStatus.ACTIVE:
        return 'En Curso';
      case EventStatus.COMPLETED:
        return 'Finalizado';
      case EventStatus.CANCELLED:
        return 'Cancelado';
    }
  }
}

class EventShift {
  final String name; // 'MANANA', 'TARDE', 'NOCHE'
  final String label; // 'Turno Mañana', 'Turno Tarde', 'Turno Noche'
  final String startTime; // '08:30'
  final String endTime; // '12:30'
  final bool enabled;

  EventShift({
    required this.name,
    required this.label,
    required this.startTime,
    required this.endTime,
    this.enabled = true,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'label': label,
        'start_time': startTime,
        'end_time': endTime,
        'enabled': enabled,
      };

  factory EventShift.fromJson(Map<String, dynamic> json) => EventShift(
        name: json['name']?.toString() ?? '',
        label: json['label']?.toString() ?? '',
        startTime: json['start_time']?.toString() ??
            json['startTime']?.toString() ??
            '',
        endTime:
            json['end_time']?.toString() ?? json['endTime']?.toString() ?? '',
        enabled: json['enabled'] == null || _parseBool(json['enabled']),
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EventShift &&
          other.name == name &&
          other.label == label &&
          other.startTime == startTime &&
          other.endTime == endTime &&
          other.enabled == enabled;

  @override
  int get hashCode => Object.hash(name, label, startTime, endTime, enabled);
}

class EventAttendeeModel {
  final String id;
  final String userId;
  final String userName;
  final String userEmail;
  final String? userPosition;
  final String? userDepartment;
  final String? documentNumber;
  final String? phoneNumber;
  final String? gender;
  final int? age;
  final String? career;
  final String? institution;
  final bool isExternal;
  final DateTime registeredAt;
  final String? notes;
  final String? shift;
  final String? photoUrl;
  final String? eventosPersonId;
  final String? eventosRegistrationId;

  EventAttendeeModel({
    required this.id,
    required this.userId,
    required this.userName,
    required this.userEmail,
    this.userPosition,
    this.userDepartment,
    this.documentNumber,
    this.phoneNumber,
    this.gender,
    this.age,
    this.career,
    this.institution,
    this.isExternal = false,
    required this.registeredAt,
    this.notes,
    this.shift,
    this.photoUrl,
    this.eventosPersonId,
    this.eventosRegistrationId,
  });

  factory EventAttendeeModel.fromJson(Map<String, dynamic> json) {
    return EventAttendeeModel(
      id: json['id']?.toString() ?? '',
      userId: json['user_id']?.toString() ?? json['userId']?.toString() ?? '',
      userName: json['user_name']?.toString() ??
          json['userName']?.toString() ??
          'Participante',
      userEmail:
          json['user_email']?.toString() ?? json['userEmail']?.toString() ?? '',
      userPosition:
          json['user_position']?.toString() ?? json['userPosition']?.toString(),
      userDepartment: json['user_department']?.toString() ??
          json['userDepartment']?.toString(),
      documentNumber: json['document_number']?.toString() ??
          json['documentNumber']?.toString() ??
          json['dni']?.toString(),
      phoneNumber: json['phone_number']?.toString() ??
          json['phoneNumber']?.toString() ??
          json['telefono']?.toString(),
      gender: json['gender']?.toString() ?? json['sexo']?.toString(),
      age: _parseInt(json['age']) ?? _parseInt(json['edad']),
      career: json['career']?.toString() ?? json['carrera']?.toString(),
      institution: json['institution']?.toString() ??
          json['institucion']?.toString() ??
          json['user_department']?.toString(),
      isExternal:
          _parseBool(json['is_external']) || _parseBool(json['isExternal']),
      registeredAt: json['registered_at'] != null
          ? (DateTime.tryParse(json['registered_at'].toString())?.toLocal() ??
              DateTime.now())
          : (json['registeredAt'] != null
              ? (DateTime.tryParse(json['registeredAt'].toString())
                      ?.toLocal() ??
                  DateTime.now())
              : DateTime.now()),
      notes: json['notes']?.toString(),
      shift: json['shift']?.toString(),
      photoUrl: json['photo_url']?.toString() ??
          json['photoUrl']?.toString() ??
          json['user_photo']?.toString() ??
          json['avatar_url']?.toString(),
      eventosPersonId: json['eventos_person_id']?.toString() ??
          json['eventosPersonId']?.toString(),
      eventosRegistrationId: json['eventos_registration_id']?.toString() ??
          json['eventosRegistrationId']?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'user_id': userId,
      'user_name': userName,
      'user_email': userEmail,
      'user_position': userPosition,
      'user_department': userDepartment,
      'document_number': documentNumber,
      'phone_number': phoneNumber,
      'gender': gender,
      'age': age,
      'career': career,
      'institution': institution,
      'is_external': isExternal,
      'registered_at': registeredAt.toIso8601String(),
      'notes': notes,
      'shift': shift,
      'photo_url': photoUrl,
      if (eventosPersonId != null) 'eventos_person_id': eventosPersonId,
      if (eventosRegistrationId != null)
        'eventos_registration_id': eventosRegistrationId,
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EventAttendeeModel &&
          other.id == id &&
          other.userId == userId &&
          other.userName == userName &&
          other.userEmail == userEmail &&
          other.userPosition == userPosition &&
          other.userDepartment == userDepartment &&
          other.documentNumber == documentNumber &&
          other.phoneNumber == phoneNumber &&
          other.gender == gender &&
          other.age == age &&
          other.career == career &&
          other.institution == institution &&
          other.isExternal == isExternal &&
          other.registeredAt == registeredAt &&
          other.notes == notes &&
          other.shift == shift &&
          other.photoUrl == photoUrl &&
          other.eventosPersonId == eventosPersonId &&
          other.eventosRegistrationId == eventosRegistrationId;

  @override
  int get hashCode => Object.hashAll([
        id,
        userId,
        userName,
        userEmail,
        userPosition,
        userDepartment,
        documentNumber,
        phoneNumber,
        gender,
        age,
        career,
        institution,
        isExternal,
        registeredAt,
        notes,
        shift,
        photoUrl,
        eventosPersonId,
        eventosRegistrationId,
      ]);
}

class EventModel {
  final String id;
  final String title;
  final String description;
  final String location;
  final DateTime startDate;
  final DateTime endDate;
  final EventType type;
  final EventModality? modality;
  final bool requiresAttendance;
  final String? qrCode;
  final String createdById;
  final String createdByName;
  final String createdByRole;
  final DateTime createdAt;
  final EventStatus status;
  final int attendeesCount;
  final List<EventAttendeeModel> attendees;
  final List<String> managerIds;
  final String? organizationalUnit;
  final String? customType;
  final List<EventShift> shifts;
  final String? imageUrl;
  final String? externalSource;
  final String? externalId;

  EventModel({
    required this.id,
    required this.title,
    required this.description,
    required this.location,
    required this.startDate,
    required this.endDate,
    required this.type,
    this.modality,
    this.requiresAttendance = true,
    this.qrCode,
    required this.createdById,
    required this.createdByName,
    required this.createdByRole,
    required this.createdAt,
    this.status = EventStatus.UPCOMING,
    this.attendeesCount = 0,
    this.attendees = const [],
    this.managerIds = const [],
    this.organizationalUnit,
    this.customType,
    this.shifts = const [],
    this.imageUrl,
    this.externalSource,
    this.externalId,
  });

  /// Identifica si el evento fue creado por el Sistema de Eventos (espejo)
  bool get isEventosMirror =>
      externalSource == 'EVENTOS' ||
      (qrCode != null && qrCode!.startsWith('EVENTOS-'));

  EventModality? get displayModality {
    if (modality != null) return modality;
    final venue = location.toLowerCase();
    final details = '$title $description $venue'.toLowerCase();
    if (RegExp(r'\bh[ií]brid[oa]\b').hasMatch(details)) {
      return EventModality.hibrido;
    }
    final remote = RegExp(
      r'\b(virtual|online|zoom|streaming|google meet|microsoft teams|en l[ií]nea)\b|meet\.google\.com|teams\.microsoft\.com',
    );
    final physical = RegExp(r'\b(presencial|auditorio|sede|hotel|campus)\b');
    final hasRemote = remote.hasMatch(details);
    final hasPhysical = RegExp(r'\bpresencial\b').hasMatch(details) ||
        (venue != 'iiap - sede central' && physical.hasMatch(venue));
    if (hasRemote && hasPhysical) return EventModality.hibrido;
    if (hasRemote) return EventModality.virtual;
    if (hasPhysical || (venue.isNotEmpty && venue != 'iiap - sede central')) {
      return EventModality.presencial;
    }
    return null;
  }

  /// Nombre legible del tipo de evento (prioriza tipo personalizado si existe)
  String get displayTypeName {
    if (customType != null && customType!.trim().isNotEmpty) {
      return customType!.trim();
    }
    return type.displayName;
  }

  bool canUserManageEvent(String? userId, String? userRole) {
    if (userId == null) return false;
    final r = (userRole ?? '').toUpperCase();
    if (r == 'SUPERADMIN' ||
        r == 'ADMIN' ||
        r == 'SUPERVISOR' ||
        r == 'ADMIN_EVENTO') {
      return true;
    }
    if (createdById == userId) return true;
    return managerIds.contains(userId);
  }

  bool get isActiveNow {
    final now = DateTime.now();
    return now.isAfter(startDate.subtract(const Duration(minutes: 30))) &&
        now.isBefore(endDate.add(const Duration(minutes: 30))) &&
        status != EventStatus.CANCELLED;
  }

  bool isUserRegistered(String userId,
      {String? email, String? documentNumber, String? shift}) {
    final cleanId = userId.trim();
    final cleanEmail = email?.trim().toLowerCase();
    final cleanDoc = documentNumber?.trim();
    final cleanShift = shift?.trim().toLowerCase();

    return attendees.any((a) {
      if (cleanShift != null &&
          cleanShift.isNotEmpty &&
          a.shift != null &&
          a.shift!.isNotEmpty) {
        if (a.shift!.trim().toLowerCase() != cleanShift) return false;
      }
      if (cleanId.isNotEmpty && a.userId.isNotEmpty && a.userId == cleanId) {
        return true;
      }
      if (cleanDoc != null &&
          cleanDoc.isNotEmpty &&
          a.documentNumber != null &&
          a.documentNumber!.isNotEmpty &&
          a.documentNumber == cleanDoc) {
        return true;
      }
      if (cleanEmail != null &&
          cleanEmail.isNotEmpty &&
          a.userEmail.isNotEmpty &&
          a.userEmail.toLowerCase() == cleanEmail) {
        return true;
      }
      return false;
    });
  }

  bool isUserModelRegistered(dynamic user, {String? shift}) {
    if (user == null) return false;
    final String uId = (user.id ?? '').toString();
    final String? uEmail = user.email?.toString();
    final String? uDoc = user.documentNumber?.toString();
    return isUserRegistered(uId,
        email: uEmail, documentNumber: uDoc, shift: shift);
  }

  factory EventModel.fromJson(Map<String, dynamic> json) {
    var rawAttendees = json['attendees'];
    List<EventAttendeeModel> attendeesList = [];
    if (rawAttendees is List) {
      attendeesList = rawAttendees
          .whereType<Map<String, dynamic>>()
          .map((item) => EventAttendeeModel.fromJson(item))
          .toList();
      attendeesList.sort((a, b) => a.registeredAt.compareTo(b.registeredAt));
    }

    var start = json['start_date'] != null
        ? (DateTime.tryParse(json['start_date'].toString())?.toLocal() ??
            DateTime.now())
        : (json['startDate'] != null
            ? (DateTime.tryParse(json['startDate'].toString())?.toLocal() ??
                DateTime.now())
            : DateTime.now());

    var end = json['end_date'] != null
        ? (DateTime.tryParse(json['end_date'].toString())?.toLocal() ??
            start.add(const Duration(hours: 1)))
        : (json['endDate'] != null
            ? (DateTime.tryParse(json['endDate'].toString())?.toLocal() ??
                start.add(const Duration(hours: 1)))
            : start.add(const Duration(hours: 1)));

    // Parse manager_ids (simple-array or list)
    List<String> parsedManagerIds = [];
    var rawShifts = json['shifts'];
    List<EventShift> parsedShifts = [];
    if (rawShifts is List) {
      parsedShifts = rawShifts
          .whereType<Map<String, dynamic>>()
          .map((item) => EventShift.fromJson(item))
          .toList();
    }

    final hasExplicitRange =
        (json['start_date'] ?? json['startDate']) != null &&
        (json['end_date'] ?? json['endDate']) != null &&
        end.isAfter(start) &&
        !(start.hour == 0 &&
            start.minute == 0 &&
            end.hour == 0 &&
            end.minute == 0);

    // Solo inferir rango desde shifts si no vino un rango horario explícito válido.
    if (!hasExplicitRange && parsedShifts.isNotEmpty) {
      final enabledShifts = parsedShifts.where((s) => s.enabled).toList();
      final active = enabledShifts.isNotEmpty ? enabledShifts : parsedShifts;
      if (active.isNotEmpty) {
        final firstShift = active.first;
        final lastShift = active.last;
        final sParts = firstShift.startTime.split(':');
        final eParts = lastShift.endTime.split(':');
        if (sParts.length >= 2 && eParts.length >= 2) {
          final sH = int.tryParse(sParts[0]);
          final sM = int.tryParse(sParts[1]);
          final eH = int.tryParse(eParts[0]);
          final eM = int.tryParse(eParts[1]);
          if (sH != null && sM != null && eH != null && eM != null) {
            start = DateTime(start.year, start.month, start.day, sH, sM);
            final sameDayEnd =
                DateTime(start.year, start.month, start.day, eH, eM);
            if (end.difference(start).inHours <= 26 && eH >= sH) {
              end = sameDayEnd;
            } else {
              end = DateTime(end.year, end.month, end.day, eH, eM);
            }
          }
        }
      }
    }

    final rawManagers = json['manager_ids'] ?? json['managerIds'];
    if (rawManagers is List) {
      parsedManagerIds = rawManagers
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty)
          .toList();
    } else if (rawManagers is String && rawManagers.trim().isNotEmpty) {
      parsedManagerIds = rawManagers
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }

    return EventModel(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      location: json['location']?.toString() ?? 'IIAP - Sede Central',
      startDate: start,
      endDate: end,
      type: EventType.fromString(json['type']?.toString()),
      modality: EventModality.fromString(
        (json['modality'] ?? json['modalidad'])?.toString(),
      ),
      requiresAttendance: _parseBool(json['requires_attendance']) ||
          _parseBool(json['requiresAttendance']),
      qrCode: json['qr_code']?.toString() ?? json['qrCode']?.toString(),
      createdById: json['created_by_id']?.toString() ??
          json['createdById']?.toString() ??
          '',
      createdByName: json['created_by_name']?.toString() ??
          json['createdByName']?.toString() ??
          'Administrador',
      createdByRole: json['created_by_role']?.toString() ??
          json['createdByRole']?.toString() ??
          'ADMIN',
      createdAt: json['created_at'] != null
          ? (DateTime.tryParse(json['created_at'].toString())?.toLocal() ??
              DateTime.now())
          : (json['createdAt'] != null
              ? (DateTime.tryParse(json['createdAt'].toString())?.toLocal() ??
                  DateTime.now())
              : DateTime.now()),
      status: EventStatus.fromString(json['status']?.toString()),
      attendeesCount: _parseInt(json['attendees_count']) ??
          _parseInt(json['attendeesCount']) ??
          attendeesList.length,
      attendees: attendeesList,
      managerIds: parsedManagerIds,
      organizationalUnit: json['organizational_unit']?.toString() ??
          json['organizationalUnit']?.toString(),
      customType:
          json['custom_type']?.toString() ?? json['customType']?.toString(),
      shifts: parsedShifts,
      imageUrl: json['image_url']?.toString() ??
          json['imageUrl']?.toString() ??
          json['cover_image']?.toString() ??
          json['coverImage']?.toString() ??
          json['image']?.toString() ??
          json['photo_url']?.toString() ??
          json['photoUrl']?.toString() ??
          json['banner_url']?.toString(),
      externalSource: json['external_source']?.toString() ??
          json['externalSource']?.toString(),
      externalId:
          json['external_id']?.toString() ?? json['externalId']?.toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'description': description,
      'location': location,
      'start_date': startDate.toIso8601String(),
      'end_date': endDate.toIso8601String(),
      'type': type.name,
      if (modality != null) 'modality': modality!.name,
      'requires_attendance': requiresAttendance,
      'qr_code': qrCode,
      'created_by_id': createdById,
      'created_by_name': createdByName,
      'created_by_role': createdByRole,
      'created_at': createdAt.toIso8601String(),
      'status': status.name,
      'attendees_count': attendeesCount,
      'attendees': attendees.map((a) => a.toJson()).toList(),
      'manager_ids': managerIds,
      'organizational_unit': organizationalUnit,
      if (customType != null && customType!.isNotEmpty)
        'custom_type': customType,
      'shifts': shifts.map((s) => s.toJson()).toList(),
      'image_url': imageUrl,
      if (externalSource != null) 'external_source': externalSource,
      if (externalId != null) 'external_id': externalId,
    };
  }

  EventModel copyWith({
    String? id,
    String? title,
    String? description,
    String? location,
    DateTime? startDate,
    DateTime? endDate,
    EventType? type,
    EventModality? modality,
    bool? requiresAttendance,
    String? qrCode,
    String? createdById,
    String? createdByName,
    String? createdByRole,
    DateTime? createdAt,
    EventStatus? status,
    int? attendeesCount,
    List<EventAttendeeModel>? attendees,
    List<String>? managerIds,
    String? organizationalUnit,
    String? customType,
    bool clearCustomType = false,
    List<EventShift>? shifts,
    String? imageUrl,
    bool clearImageUrl = false,
    String? externalSource,
    String? externalId,
  }) {
    return EventModel(
      id: id ?? this.id,
      title: title ?? this.title,
      description: description ?? this.description,
      location: location ?? this.location,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      type: type ?? this.type,
      modality: modality ?? this.modality,
      requiresAttendance: requiresAttendance ?? this.requiresAttendance,
      qrCode: qrCode ?? this.qrCode,
      createdById: createdById ?? this.createdById,
      createdByName: createdByName ?? this.createdByName,
      createdByRole: createdByRole ?? this.createdByRole,
      createdAt: createdAt ?? this.createdAt,
      status: status ?? this.status,
      attendeesCount: attendeesCount ?? this.attendeesCount,
      attendees: attendees ?? this.attendees,
      managerIds: managerIds ?? this.managerIds,
      organizationalUnit: organizationalUnit ?? this.organizationalUnit,
      customType: clearCustomType ? null : (customType ?? this.customType),
      shifts: shifts ?? this.shifts,
      imageUrl: clearImageUrl ? null : (imageUrl ?? this.imageUrl),
      externalSource: externalSource ?? this.externalSource,
      externalId: externalId ?? this.externalId,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is EventModel &&
        other.id == id &&
        other.title == title &&
        other.description == description &&
        other.location == location &&
        other.startDate == startDate &&
        other.endDate == endDate &&
        other.type == type &&
        other.modality == modality &&
        other.requiresAttendance == requiresAttendance &&
        other.qrCode == qrCode &&
        other.createdById == createdById &&
        other.customType == customType &&
        other.createdByName == createdByName &&
        other.createdByRole == createdByRole &&
        other.createdAt == createdAt &&
        other.status == status &&
        other.imageUrl == imageUrl &&
        other.organizationalUnit == organizationalUnit &&
        other.externalSource == externalSource &&
        other.externalId == externalId &&
        other.attendeesCount == attendeesCount &&
        listEquals(other.attendees, attendees) &&
        listEquals(other.managerIds, managerIds) &&
        listEquals(other.shifts, shifts);
  }

  @override
  int get hashCode => Object.hashAll([
        id,
        title,
        description,
        location,
        startDate,
        endDate,
        type,
        modality,
        requiresAttendance,
        qrCode,
        createdById,
        createdByName,
        createdByRole,
        createdAt,
        status,
        imageUrl,
        organizationalUnit,
        customType,
        externalSource,
        externalId,
        attendeesCount,
        Object.hashAll(attendees),
        Object.hashAll(managerIds),
        Object.hashAll(shifts),
      ]);
}
