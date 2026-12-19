import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/api_config.dart';
import '../models/event_model.dart';
import '../models/office_catalog.dart';
import '../models/user_model.dart';
import 'api_client.dart';
import 'storage_service.dart';
import 'connectivity_service.dart';
import 'notification_service.dart';

class EventService {
  static const String _localEventsKey = 'local_stored_events_v1';
  static const String _pendingOfflineEventsKey = 'pending_offline_events_v2';
  static const String _pendingOfflineAttendeesKey =
      'pending_offline_event_attendees_v2';
  static const String _knownEventIdsKey = 'known_event_ids_v2';
  static const String _modalityOverridesKey = 'event_modality_overrides_v1';

  static final ValueNotifier<List<EventModel>> eventsNotifier =
      ValueNotifier<List<EventModel>>([]);
  static final ValueNotifier<bool?> eventsServerConfirmedNotifier =
      ValueNotifier<bool?>(null);

  /// Notificador reactivo cuando se crea un nuevo evento institucional para avisar a la interfaz en primer plano
  static final ValueNotifier<EventModel?> newEventAlertNotifier =
      ValueNotifier<EventModel?>(null);

  static Timer? _liveSyncTimer;
  static Future<List<EventModel>>? _eventsRefresh;
  static DateTime? _nextLiveRetry;
  static bool _eventRemindersSyncedOnce = false;
  static final Set<String> _deletedEventIds = <String>{};

  /// Inicia la sincronización continua en segundo plano (cada 30 segundos)
  static void startLiveSync({Duration interval = const Duration(seconds: 30)}) {
    _liveSyncTimer?.cancel();
    void refresh() {
      final retryAt = _nextLiveRetry;
      if (ConnectivityService.isOnline &&
          (retryAt == null || !DateTime.now().isBefore(retryAt))) {
        unawaited(getEvents().then<void>((_) {}, onError: (Object error) {
          debugPrint('EventService: error al cargar la caché local: $error');
        }));
      }
    }

    _liveSyncTimer = Timer.periodic(interval, (_) => refresh());
    refresh();
  }

  /// Detiene la sincronización en tiempo real al suspender la app
  static void stopLiveSync() {
    _liveSyncTimer?.cancel();
    _liveSyncTimer = null;
  }

  /// Agrega o actualiza un evento en la memoria local y lo persiste de inmediato
  static void addOrUpdateLocalEvent(EventModel event) {
    _updateLocalList(event);
  }

  /// Inicializa los eventos desde el almacenamiento local (offline-first) y sincroniza en segundo plano
  static Future<List<EventModel>> getEvents({bool forceRefresh = false}) {
    if (forceRefresh) {
      _nextLiveRetry = null;
      return _eventsRefresh ??=
          _fetchEvents(forceRefresh: true).whenComplete(() {
        _eventsRefresh = null;
      });
    }
    final retryAt = _nextLiveRetry;
    if (retryAt != null &&
        DateTime.now().isBefore(retryAt) &&
        eventsNotifier.value.isNotEmpty) {
      return Future<List<EventModel>>.value(eventsNotifier.value);
    }
    return _eventsRefresh ??= _fetchEvents().whenComplete(() {
      _eventsRefresh = null;
    });
  }

  static Future<List<EventModel>> _fetchEvents({
    bool forceRefresh = false,
  }) async {
    // 1. Carga inmediata desde la caché local si aún no hay eventos en memoria
    if (eventsNotifier.value.isEmpty || forceRefresh) {
      final beforeCacheRead = eventsNotifier.value;
      final localList = await _loadFromLocalCache();
      final cleanList =
          localList.where((e) => !e.id.startsWith('evt_seed_')).toList();
      cleanList.sort((a, b) => b.startDate.compareTo(a.startDate));
      if (cleanList.isNotEmpty &&
          beforeCacheRead.isEmpty &&
          identical(beforeCacheRead, eventsNotifier.value)) {
        eventsNotifier.value = cleanList;
      }
    }

    // 2. Consulta y sincronización en segundo plano con el backend
    try {
      final beforeRequest = eventsNotifier.value;
      final response = await ApiClient.get(
        ApiConfig.eventsAll,
        timeout: const Duration(seconds: 25),
      );
      _nextLiveRetry = null;
      List<dynamic>? rawList;
      if (response is List) {
        rawList = response;
      } else if (response is Map<String, dynamic>) {
        if (response['data'] is List) {
          rawList = response['data'] as List;
        } else if (response['events'] is List) {
          rawList = response['events'] as List;
        } else if (response['items'] is List) {
          rawList = response['items'] as List;
        }
      }

      if (rawList != null) {
        if (rawList.any((item) =>
            item is! Map<String, dynamic> ||
            (item['id'] ?? '').toString().trim().isEmpty)) {
          throw const FormatException('La agenda recibida está incompleta.');
        }
        final modalityOverrides = await _loadModalityOverrides();
        final list = rawList
            .whereType<Map<String, dynamic>>()
            .map((json) {
              var ev = EventModel.fromJson(json);
              final existing =
                  eventsNotifier.value.cast<EventModel?>().firstWhere(
                        (e) => e?.id == ev.id,
                        orElse: () => null,
                      );
              if (ev.modality == null) {
                final override = modalityOverrides[ev.id] ?? existing?.modality;
                if (override != null) {
                  ev = ev.copyWith(modality: override);
                }
              }
              if ((ev.imageUrl == null || ev.imageUrl!.isEmpty) &&
                  existing?.imageUrl != null &&
                  existing!.imageUrl!.isNotEmpty) {
                ev = ev.copyWith(imageUrl: existing.imageUrl);
              }
              return ev;
            })
            .where((e) => !e.id.startsWith('evt_seed_'))
            .where((e) =>
                !_deletedEventIds.contains(e.id) &&
                (e.externalId == null ||
                    !_deletedEventIds.contains(e.externalId)))
            .toList();

        if (list.map((e) => e.id).toSet().length != list.length) {
          throw const FormatException(
              'La agenda contiene identificadores repetidos.');
        }

        // Solo preservar eventos cuya creación aún está pendiente. El prefijo evt_
        // por sí solo no significa que el evento siga siendo local: el servidor
        // también puede devolver IDs con ese formato.
        final pendingIds = await _getPendingOfflineEventIds();
        list.removeWhere((e) =>
            _deletedEventIds.contains(e.id) ||
            (e.externalId != null && _deletedEventIds.contains(e.externalId)));
        // Una creación, edición o eliminación posterior tiene prioridad
        // sobre la respuesta de una consulta iniciada antes del cambio.
        if (!identical(beforeRequest, eventsNotifier.value)) {
          return eventsNotifier.value;
        }
        final pendingLocals = eventsNotifier.value
            .where((e) =>
                pendingIds.contains(e.id) &&
                !_deletedEventIds.contains(e.id) &&
                (e.externalId == null ||
                    !_deletedEventIds.contains(e.externalId)) &&
                !list.any((serverE) => serverE.id == e.id))
            .toList();
        final merged = [...pendingLocals, ...list];
        merged.sort((a, b) => b.startDate.compareTo(a.startDate));

        // Solo notificar si la lista ha cambiado de contenido para evitar parpadeos y re-renders continuos
        final currentList = eventsNotifier.value;
        bool hasChanges = currentList.length != merged.length;
        if (!hasChanges) {
          for (int i = 0; i < currentList.length; i++) {
            if (currentList[i] != merged[i]) {
              hasChanges = true;
              break;
            }
          }
        }

        if (hasChanges) {
          eventsNotifier.value = merged;
          await _saveToLocalCache(merged, force: true);
        }
        eventsServerConfirmedNotifier.value = true;

        // Detección y notificación automática de eventos creados por otros roles
        _checkAndNotifyNewEvents(merged);

        // Programar recordatorios offline en el SO solo cuando la lista cambia (o en la primera sincronización)
        if (hasChanges || !_eventRemindersSyncedOnce) {
          _eventRemindersSyncedOnce = true;
          final now = DateTime.now();
          for (final evt in list) {
            if (evt.status == EventStatus.CANCELLED ||
                evt.status == EventStatus.COMPLETED) {
              await NotificationService.cancelEventReminders(evt.id);
            } else if (evt.startDate.isAfter(now) || evt.endDate.isAfter(now)) {
              NotificationService.scheduleEventReminders(
                eventId: evt.id,
                title: evt.title,
                location: evt.location,
                startDate: evt.startDate,
                endDate: evt.endDate,
              );
            }
          }
        }

        // Sincronizar en segundo plano eventos o asistencias generadas offline
        syncPendingEventData();

        return eventsNotifier.value;
      }
    } on TimeoutException {
      _nextLiveRetry = DateTime.now().add(const Duration(minutes: 1));
      debugPrint(
          'EventService: /api/events superó el tiempo de espera. Usando caché local.');
    } catch (e) {
      debugPrint(
          'EventService: error al sincronizar /api/events. Usando caché local: $e');
    }

    eventsServerConfirmedNotifier.value = false;
    return eventsNotifier.value;
  }

  /// Detecta eventos nuevos y emite notificación del sistema a todos los roles
  static Future<void> _checkAndNotifyNewEvents(List<EventModel> events) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final knownIds =
          prefs.getStringList(_knownEventIdsKey)?.toSet() ?? <String>{};

      // Si es la primera instalación/inicialización, registramos los eventos actuales sin disparar alertas masivas
      if (!prefs.containsKey(_knownEventIdsKey)) {
        await prefs.setStringList(
            _knownEventIdsKey, events.map((e) => e.id).toList());
        return;
      }

      final newEvents = events
          .where((e) =>
              !knownIds.contains(e.id) &&
              e.status != EventStatus.CANCELLED &&
              e.status != EventStatus.COMPLETED)
          .toList();
      if (newEvents.isNotEmpty) {
        for (final ev in newEvents) {
          knownIds.add(ev.id);
          final dayStr =
              '${ev.startDate.day.toString().padLeft(2, '0')}/${ev.startDate.month.toString().padLeft(2, '0')}';
          final hour =
              ev.startDate.hour % 12 == 0 ? 12 : ev.startDate.hour % 12;
          final minute = ev.startDate.minute.toString().padLeft(2, '0');
          final ampm = ev.startDate.hour >= 12 ? 'PM' : 'AM';
          final timeStr = '$hour:$minute $ampm';

          NotificationService.showNotification(
            id: ev.id.hashCode,
            title: '📢 Nuevo Evento: ${ev.title}',
            body:
                '${ev.location} • Inicia el $dayStr a las $timeStr. ¡Participa!',
          );

          // Emitir a la interfaz para mostrar aviso visual reactivo en pantalla a cualquier rol conectado
          newEventAlertNotifier.value = ev;
        }
        await prefs.setStringList(_knownEventIdsKey, knownIds.toList());
      }
    } catch (e) {
      debugPrint(
          'EventService: Error al procesar notificaciones de eventos nuevos: $e');
    }
  }

  /// Obtiene los detalles actualizados de un evento individual (incluye lista completa de asistentes)
  static Future<EventModel?> getEventById(String eventId) async {
    try {
      final response = await ApiClient.get(ApiConfig.eventById(eventId));
      if (response is Map<String, dynamic> &&
          response['id']?.toString() == eventId) {
        var serverEvent = EventModel.fromJson(response);
        final existing = eventsNotifier.value.cast<EventModel?>().firstWhere(
              (e) => e?.id == eventId,
              orElse: () => null,
            );
        if (serverEvent.modality == null) {
          final overrides = await _loadModalityOverrides();
          final override = overrides[eventId] ?? existing?.modality;
          if (override != null) {
            serverEvent = serverEvent.copyWith(modality: override);
          }
        }
        if ((serverEvent.imageUrl == null || serverEvent.imageUrl!.isEmpty) &&
            existing?.imageUrl != null &&
            existing!.imageUrl!.isNotEmpty) {
          serverEvent = serverEvent.copyWith(imageUrl: existing.imageUrl);
        }
        _updateLocalList(serverEvent);
        return serverEvent;
      }
    } catch (e) {
      debugPrint(
          'EventService.getEventById: Error al consultar backend ($eventId): $e');
    }
    return null;
  }

  /// Crea un nuevo evento (Solo Admin o Supervisor)
  static Future<EventModel> createEvent({
    required String title,
    required String description,
    required String location,
    required DateTime startDate,
    required DateTime endDate,
    required EventType type,
    required bool requiresAttendance,
    EventModality? modality,
    String? organizationalUnit,
    List<EventShift>? shifts,
    String? imageUrl,
    String? createdByName,
    String? customType,
  }) async {
    final currentUser = StorageService.currentUser;
    if (currentUser == null || !currentUser.canManageEvents) {
      throw ApiException('Tu rol no tiene permiso para crear eventos.', 403);
    }

    final newId =
        'evt_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}';
    final qrToken = 'IIAP-EVT-$newId';
    final effectiveCreatedByName =
        (createdByName != null && createdByName.trim().isNotEmpty)
            ? createdByName.trim()
            : currentUser.fullName;
    final effectiveCustomType =
        (customType != null && customType.trim().isNotEmpty)
            ? customType.trim()
            : null;

    final event = EventModel(
      id: newId,
      pendingCreation: true,
      title: title.trim(),
      description: description.trim(),
      location: location.trim(),
      startDate: startDate,
      endDate: endDate,
      type: type,
      modality: modality,
      requiresAttendance: requiresAttendance,
      qrCode: qrToken,
      createdById: currentUser.id,
      createdByName: effectiveCreatedByName,
      createdByRole: currentUser.role.name,
      createdAt: DateTime.now(),
      status: EventStatus.UPCOMING,
      attendeesCount: 0,
      attendees: [],
      organizationalUnit: organizationalUnit?.trim(),
      customType: effectiveCustomType,
      shifts: shifts ?? [],
      imageUrl: imageUrl,
    );

    // En línea, los errores del servidor deben llegar a la pantalla. Guardar
    // silenciosamente un duplicado local tras un 401/400 aparentaba éxito sin
    // haber creado el evento en el servidor.
    if (ConnectivityService.isOnline) {
      final createPayload = {
        'title': title.trim(),
        'description': description.trim(),
        'location': location.trim(),
        'start_date': startDate.toUtc().toIso8601String(),
        'end_date': endDate.toUtc().toIso8601String(),
        'type': type.name,
        if (modality != null) 'modality': modality.name,
        'requires_attendance': requiresAttendance,
        'qr_code': qrToken,
        'created_by_name': effectiveCreatedByName,
        if (effectiveCustomType != null) 'custom_type': effectiveCustomType,
        if (organizationalUnit != null && organizationalUnit.trim().isNotEmpty)
          'organizational_unit': organizationalUnit.trim(),
        if (shifts != null && shifts.isNotEmpty)
          'shifts': shifts.map((s) => s.toJson()).toList(),
        if (imageUrl != null && imageUrl.isNotEmpty) 'image_url': imageUrl,
      };
      final res = await _postEventWithModalityFallback(createPayload);
      if (res is! Map<String, dynamic> || res['id'] == null) {
        throw ApiException('El servidor no devolvió el evento creado.', 502);
      }

      var serverEvent = EventModel.fromJson(res);
      if (modality != null) {
        await _saveModalityOverride(serverEvent.id, modality);
      }
      if (serverEvent.modality == null && modality != null) {
        serverEvent = serverEvent.copyWith(modality: modality);
      }
      if ((serverEvent.imageUrl == null || serverEvent.imageUrl!.isEmpty) &&
          imageUrl != null &&
          imageUrl.isNotEmpty) {
        serverEvent = serverEvent.copyWith(imageUrl: imageUrl);
      }
      final current = List<EventModel>.from(eventsNotifier.value)
        ..removeWhere((item) => item.id == serverEvent.id || item.id == newId)
        ..insert(0, serverEvent);
      eventsNotifier.value = current;
      await _saveToLocalCache(current, force: true);

      final prefs = await SharedPreferences.getInstance();
      final knownIds = prefs.getStringList(_knownEventIdsKey) ?? [];
      if (!knownIds.contains(serverEvent.id)) {
        knownIds.add(serverEvent.id);
        await prefs.setStringList(_knownEventIdsKey, knownIds);
      }
      NotificationService.showNotification(
        id: serverEvent.id.hashCode,
        title: '📅 Evento Creado Exitosamente',
        body: 'Se ha creado el evento institucional "${serverEvent.title}".',
      );
      return serverEvent;
    }

    // Guardado local si el backend falló o estamos offline
    final current = List<EventModel>.from(eventsNotifier.value);
    current.insert(0, event);
    eventsNotifier.value = current;
    await _saveToLocalCache(current, force: true);

    // Encolar para sincronizar en segundo plano cuando vuelva Internet
    await _queueOfflineCreatedEvent(event);
    try {
      final prefs = await SharedPreferences.getInstance();
      final knownIds = prefs.getStringList(_knownEventIdsKey) ?? [];
      if (!knownIds.contains(event.id)) {
        knownIds.add(event.id);
        await prefs.setStringList(_knownEventIdsKey, knownIds);
      }
    } catch (_) {}
    NotificationService.showNotification(
      id: event.id.hashCode,
      title: '📅 Evento guardado sin conexión',
      body: '"${event.title}" se sincronizará cuando haya conexión.',
    );

    return event;
  }

  static void _requireAssignmentForManager(String eventId) {
    final user = StorageService.currentUser;
    if (user == null || user.role != UserRole.GESTOR_EVENTO) return;
    final authorized = eventsNotifier.value.any((event) =>
        event.id == eventId &&
        event.canUserManageEvent(user.id, user.role.name));
    if (!authorized) {
      throw ApiException(
          'No tienes asignado este evento. Actualiza la agenda.', 403);
    }
  }

  /// Actualiza un evento
  static Future<EventModel> updateEvent(EventModel event) async {
    _requireAssignmentForManager(event.id);
    if (event.isEventosMirror) {
      throw ApiException(
          'Este evento se administra desde el Sistema de Eventos.', 409);
    }

    final pendingIds = await _getPendingOfflineEventIds();
    if (pendingIds.contains(event.id)) {
      await _replaceQueuedOfflineEvent(event);
      _updateLocalList(event);
      await _saveToLocalCache(eventsNotifier.value, force: true);
      return event;
    }

    final updatePayload = {
      'title': event.title,
      'description': event.description,
      'location': event.location,
      'start_date': event.startDate.toUtc().toIso8601String(),
      'end_date': event.endDate.toUtc().toIso8601String(),
      'type': event.type.name,
      if (event.modality != null) 'modality': event.modality!.name,
      'requires_attendance': event.requiresAttendance,
      'status': event.status.name,
      if (event.createdByName.trim().isNotEmpty)
        'created_by_name': event.createdByName.trim(),
      // En una actualización, null/vacío significa borrar el valor anterior.
      'custom_type': event.customType?.trim().isNotEmpty == true
          ? event.customType!.trim()
          : null,
      'organizational_unit': event.organizationalUnit?.trim().isNotEmpty == true
          ? event.organizationalUnit!.trim()
          : null,
      'shifts': event.shifts.map((s) => s.toJson()).toList(),
      'image_url': (event.imageUrl != null && event.imageUrl!.isNotEmpty)
          ? event.imageUrl
          : null,
    };
    final res = await _patchEventWithModalityFallback(
      ApiConfig.eventById(event.id),
      updatePayload,
    );
    if (res is! Map<String, dynamic> || res['id'] == null) {
      throw ApiException('El servidor no devolvió el evento actualizado.', 502);
    }

    var updated = EventModel.fromJson(res);
    if (event.modality != null) {
      await _saveModalityOverride(updated.id, event.modality!);
    }
    if (updated.modality == null && event.modality != null) {
      updated = updated.copyWith(modality: event.modality);
    }
    if ((updated.imageUrl == null || updated.imageUrl!.isEmpty) &&
        event.imageUrl != null &&
        event.imageUrl!.isNotEmpty) {
      updated = updated.copyWith(imageUrl: event.imageUrl);
    }
    _updateLocalList(updated);
    await _saveToLocalCache(eventsNotifier.value, force: true);
    return updated;
  }

  static void _updateLocalList(EventModel updated) {
    final list = List<EventModel>.from(eventsNotifier.value);
    final idx = list.indexWhere((e) => e.id == updated.id);
    if (idx != -1) {
      if (list[idx] == updated) {
        // Ningún campo del evento cambió: evitamos notificar a listeners para prevenir parpadeos en pantalla
        return;
      }
      list[idx] = updated;
    } else {
      list.insert(0, updated);
    }
    eventsNotifier.value = list;
    _saveToLocalCache(list);
  }

  /// Elimina o cancela un evento
  static Future<void> deleteEvent(String eventId) async {
    _requireAssignmentForManager(eventId);
    final currentUser = StorageService.currentUser;
    if (currentUser?.canManageEvents != true) {
      throw ApiException('Tu rol no tiene permiso para eliminar eventos.', 403);
    }

    final cleanId = eventId.trim();
    final existingEvent = eventsNotifier.value
        .where((e) => e.id == cleanId || e.id == eventId)
        .firstOrNull;
    if (existingEvent != null && existingEvent.isEventosMirror) {
      throw ApiException(
          'Este evento se administra desde el Sistema de Eventos.', 409);
    }
    final pendingIds = await _getPendingOfflineEventIds();
    final isPendingOffline = pendingIds.contains(cleanId) ||
        (existingEvent != null && pendingIds.contains(existingEvent.id));
    _deletedEventIds.add(cleanId);
    if (existingEvent != null) {
      _deletedEventIds.add(existingEvent.id);
      if (existingEvent.externalId != null) {
        _deletedEventIds.add(existingEvent.externalId!);
      }
    }

    // 1. Remoción optimista inmediata de la memoria reactiva (desaparece al instante en la UI)
    final list = List<EventModel>.from(eventsNotifier.value);
    list.removeWhere((e) =>
        e.id == cleanId ||
        e.id == eventId ||
        (existingEvent != null &&
            (e.id == existingEvent.id ||
                (existingEvent.externalId != null &&
                    e.id == existingEvent.externalId))) ||
        (e.externalId != null &&
            (e.externalId == cleanId ||
                (existingEvent != null &&
                    e.externalId == existingEvent.externalId))));
    eventsNotifier.value = list;

    // 2. Persistir inmediatamente en caché local en disco (forzado sin retraso)
    await _saveToLocalCache(list, force: true);

    // 3. Cancelar alertas usando los IDs con los que el evento pudo haberse
    // programado (ID interno y, para eventos espejo, ID externo).
    final reminderIds = <String>{cleanId};
    if (existingEvent != null) {
      reminderIds.add(existingEvent.id);
      if (existingEvent.externalId != null &&
          existingEvent.externalId!.isNotEmpty) {
        reminderIds.add(existingEvent.externalId!);
      }
    }
    for (final reminderId in reminderIds) {
      await NotificationService.cancelEventReminders(reminderId);
    }

    // Si el evento todavía no existe en el servidor, quitarlo de la cola evita
    // que una eliminación offline termine creando el evento al recuperar red.
    if (isPendingOffline) {
      final prefs = await SharedPreferences.getInstance();
      final eventIds = {cleanId, if (existingEvent != null) existingEvent.id};
      final queuedEvents = prefs.getStringList(_pendingOfflineEventsKey) ?? [];
      await prefs.setStringList(
        _pendingOfflineEventsKey,
        queuedEvents.where((raw) {
          try {
            final item = jsonDecode(raw);
            return item is! Map || !eventIds.contains(item['id']?.toString());
          } catch (_) {
            return true;
          }
        }).toList(),
      );
      final queuedAttendees =
          prefs.getStringList(_pendingOfflineAttendeesKey) ?? [];
      await prefs.setStringList(
        _pendingOfflineAttendeesKey,
        queuedAttendees.where((raw) {
          try {
            final item = jsonDecode(raw);
            return item is! Map ||
                !eventIds.contains(item['event_id']?.toString());
          } catch (_) {
            return true;
          }
        }).toList(),
      );
      return;
    }

    // 4. Llamada al backend para eliminación definitiva
    try {
      await ApiClient.delete(ApiConfig.eventById(cleanId));
    } catch (e) {
      // Si el evento ya no existe en el backend (404), la eliminación fue exitosa.
      if (e is ApiException && e.statusCode == 404) return;

      _deletedEventIds.remove(cleanId);
      if (existingEvent != null) {
        _deletedEventIds.remove(existingEvent.id);
        if (existingEvent.externalId != null) {
          _deletedEventIds.remove(existingEvent.externalId!);
        }
      }

      // Si falló por red, permisos o error del servidor, restaurar el evento
      // y sus recordatorios antes de devolver el error a la pantalla.
      if (existingEvent != null) {
        final restoreList = List<EventModel>.from(eventsNotifier.value);
        if (!restoreList.any((e) => e.id == existingEvent.id)) {
          restoreList.add(existingEvent);
          restoreList.sort((a, b) => b.startDate.compareTo(a.startDate));
          eventsNotifier.value = restoreList;
          await _saveToLocalCache(restoreList, force: true);
          if (existingEvent.startDate.isAfter(DateTime.now()) ||
              existingEvent.endDate.isAfter(DateTime.now())) {
            await NotificationService.restoreEventReminders(
              eventId: existingEvent.id,
              title: existingEvent.title,
              location: existingEvent.location,
              startDate: existingEvent.startDate,
              endDate: existingEvent.endDate,
            );
          }
        }
      }
      rethrow;
    }
  }

  /// Elimina a un participante de un evento (Solo Administrador y Supervisor)
  static Future<EventModel> removeAttendee({
    required String eventId,
    required String attendeeId,
  }) async {
    _requireAssignmentForManager(eventId);
    final currentUser = StorageService.currentUser;
    if (currentUser?.canManageEvents != true) {
      throw ApiException(
          'Tu rol no tiene permiso para eliminar participantes.', 403);
    }

    final pendingIds = await _getPendingOfflineEventIds();
    final targetEvent =
        eventsNotifier.value.where((e) => e.id == eventId).firstOrNull;
    if (pendingIds.contains(eventId)) {
      if (targetEvent == null) {
        throw ApiException(
            'No se encontró el evento para eliminar al participante.');
      }
      final updated = _withoutAttendee(targetEvent, attendeeId);
      await _replaceQueuedOfflineEvent(updated);
      final prefs = await SharedPreferences.getInstance();
      final queued = prefs.getStringList(_pendingOfflineAttendeesKey) ?? [];
      await prefs.setStringList(
        _pendingOfflineAttendeesKey,
        queued.where((raw) {
          try {
            final item = jsonDecode(raw);
            final attendee = item is Map ? item['attendee'] : null;
            return item is! Map ||
                item['event_id']?.toString() != eventId ||
                attendee is! Map ||
                (attendee['id']?.toString() != attendeeId &&
                    attendee['user_id']?.toString() != attendeeId &&
                    attendee['userId']?.toString() != attendeeId);
          } catch (_) {
            return true;
          }
        }).toList(),
      );
      _updateLocalList(updated);
      await _saveToLocalCache(eventsNotifier.value, force: true);
      return updated;
    }

    // No convertir un error de autorización, validación o red en una eliminación
    // local ficticia: el servidor es la fuente de verdad para eventos sincronizados.
    final res = await ApiClient.delete(
      ApiConfig.eventDeleteAttendee(eventId, attendeeId),
    );
    if (res is Map<String, dynamic> && res['id'] != null) {
      final updated = EventModel.fromJson(res);
      _updateLocalList(updated);
      await _saveToLocalCache(eventsNotifier.value, force: true);
      return updated;
    }

    if (targetEvent == null) {
      throw ApiException(
          'Se eliminó el participante, pero no se encontró el evento en la caché local.');
    }
    final updated = _withoutAttendee(targetEvent, attendeeId);
    _updateLocalList(updated);
    await _saveToLocalCache(eventsNotifier.value, force: true);
    return updated;
  }

  static EventModel _withoutAttendee(EventModel event, String attendeeId) {
    final updatedAttendees = event.attendees
        .where((attendee) =>
            attendee.id != attendeeId && attendee.userId != attendeeId)
        .toList();
    final removedCount = event.attendees.length - updatedAttendees.length;
    return event.copyWith(
      attendees: updatedAttendees,
      attendeesCount:
          max(updatedAttendees.length, event.attendeesCount - removedCount),
    );
  }

  /// Registra manualmente a un participante en un evento (Solo Administrador y Supervisor)
  static Future<EventModel> registerManualAttendee({
    required String eventId,
    required String fullName,
    required String documentNumber,
    required String phoneNumber,
    required String email,
    String? gender,
    int? age,
    String? career,
    String? institution,
    String? position,
    String? notes,
    String? shift,
  }) async {
    _requireAssignmentForManager(eventId);
    final currentUser = StorageService.currentUser;
    if (currentUser?.canManageEvents != true) {
      throw ApiException(
          'Tu rol no tiene permiso para registrar participantes manualmente.',
          403);
    }

    gender = selectionValue(gender);
    shift = selectionValue(shift);
    final body = {
      'user_name': fullName.trim(),
      'document_number': documentNumber.trim(),
      'phone_number': phoneNumber.trim(),
      'user_email': email.trim().toLowerCase(),
      if (gender != null && gender.isNotEmpty) 'gender': gender.trim(),
      if (age != null) 'age': age,
      if (career != null && career.isNotEmpty) 'career': career.trim(),
      if (institution != null && institution.isNotEmpty)
        'institution': institution.trim(),
      if (position != null && position.isNotEmpty)
        'user_position': position.trim(),
      if (notes != null && notes.isNotEmpty) 'notes': notes.trim(),
      if (shift != null && shift.isNotEmpty) 'shift': shift.trim(),
      'is_external': true,
      'registered_at': DateTime.now().toUtc().toIso8601String(),
    };

    // En línea, solo confirmar el registro cuando lo acepte el servidor.
    if (ConnectivityService.isOnline) {
      final res = await ApiClient.post(
        ApiConfig.eventRegisterAttendance(eventId),
        body: body,
      );
      if (res is! Map<String, dynamic> || res['id'] == null) {
        throw ApiException(
            'El servidor no devolvió el evento actualizado.', 502);
      }
      final updated = EventModel.fromJson(res);
      if (updated.id != eventId ||
          !updated.attendees.any((a) =>
              a.documentNumber?.trim() == documentNumber.trim() &&
              a.userEmail.trim().toLowerCase() == email.trim().toLowerCase() &&
              (shift == null || shift.isEmpty || a.shift == shift))) {
        throw ApiException(
            'No se pudo confirmar al asistente en el evento.', 502);
      }
      _updateLocalList(updated);
      await _saveToLocalCache(eventsNotifier.value, force: true);
      return updated;
    }

    // 2. Fallback local (resiliente para eventos creados offline)
    var list = List<EventModel>.from(eventsNotifier.value);
    var idx = list.indexWhere((e) => e.id == eventId);
    if (idx != -1) {
      final targetEvent = list[idx];
      final docTrimmed = documentNumber.trim();
      final emailTrimmed = email.trim().toLowerCase();
      final exists = targetEvent.attendees.any(
        (a) =>
            (shift != null && shift.isNotEmpty ? a.shift == shift : true) &&
            ((docTrimmed.isNotEmpty && a.documentNumber == docTrimmed) ||
                (emailTrimmed.isNotEmpty &&
                    a.userEmail.toLowerCase() == emailTrimmed)),
      );
      if (exists) {
        throw ApiException(
            'El participante ya se encuentra registrado con este DNI o correo.');
      }

      final newAtt = EventAttendeeModel(
        id: 'att_manual_${DateTime.now().millisecondsSinceEpoch}',
        userId: '',
        userName: fullName.trim(),
        userEmail: email.trim().toLowerCase(),
        documentNumber: documentNumber.trim(),
        phoneNumber: phoneNumber.trim(),
        gender: gender?.trim(),
        age: age,
        career: career?.trim(),
        institution: institution?.trim(),
        userPosition: position?.trim(),
        notes: notes?.trim() ?? 'Registro manual por Administrador',
        shift: shift,
        isExternal: true,
        registeredAt: DateTime.now(),
      );
      final updatedAttendees =
          List<EventAttendeeModel>.from(targetEvent.attendees)
            ..insert(0, newAtt);
      final updatedEvent = targetEvent.copyWith(
        attendees: updatedAttendees,
        attendeesCount: updatedAttendees.length,
      );
      list[idx] = updatedEvent;
      eventsNotifier.value = list;
      await _saveToLocalCache(list, force: true);

      // Encolar para sincronizar cuando haya conexión.
      await _queueOfflineEventAttendance(eventId, newAtt);

      return updatedEvent;
    }

    throw ApiException(
        'No se encontró el evento para registrar al participante.');
  }

  /// Registra la asistencia de un colaborador a un evento (Soporte Offline y Multi-Dispositivo)
  static Future<EventModel> registerAttendance({
    required String eventId,
    String? shift,
  }) async {
    final currentUser = StorageService.currentUser;
    if (currentUser == null) {
      throw ApiException('Debes iniciar sesión para marcar asistencia.', 401);
    }
    if (!currentUser.canConfirmEventAttendance) {
      throw ApiException(
          'Tu rol no permite confirmar asistencia propia en eventos.', 403);
    }

    shift = selectionValue(shift);
    final safeEmail = currentUser.email.trim().toLowerCase();
    if (!safeEmail.contains('@')) {
      throw ApiException(
          'Completa tu correo en Perfil antes de registrar asistencia.');
    }

    // 1. Intentar llamada al backend si hay conectividad
    if (ConnectivityService.isOnline) {
      final body = {
        'user_id': currentUser.id,
        'user_name': currentUser.fullName,
        'user_email': safeEmail,
        'user_position': currentUser.position ?? '',
        'user_department': currentUser.officeLocation ?? '',
        'document_number': currentUser.documentNumber ?? '',
        'phone_number': currentUser.phoneNumber ?? '',
        'is_external': false,
        if (shift != null && shift.isNotEmpty) 'shift': shift.trim(),
        'registered_at': DateTime.now().toUtc().toIso8601String(),
      };
      final res = await ApiClient.post(
        ApiConfig.eventRegisterAttendance(eventId),
        body: body,
      );
      if (res is! Map<String, dynamic> || res['id'] == null) {
        throw ApiException(
            'El servidor no devolvió el evento actualizado.', 502);
      }
      final updated = EventModel.fromJson(res);
      if (updated.id != eventId ||
          !updated.isUserModelRegistered(currentUser, shift: shift)) {
        throw ApiException(
            'No se pudo confirmar tu asistencia en el evento.', 502);
      }
      _updateLocalList(updated);
      await _saveToLocalCache(eventsNotifier.value, force: true);
      return updated;
    }

    // Sin conexión solo se admite un evento ya guardado por la aplicación.
    final list = List<EventModel>.from(eventsNotifier.value);
    final idx = list.indexWhere((e) => e.id == eventId);
    if (idx == -1) {
      throw ApiException(
          'Conéctate para verificar este evento antes de registrar asistencia.');
    }

    final targetEvent = list[idx];

    // Verificar si ya registró asistencia en este dispositivo
    if (targetEvent.isUserModelRegistered(currentUser, shift: shift)) {
      throw ApiException(
        shift != null && shift.isNotEmpty
            ? 'Ya registraste tu asistencia para el turno "$shift" en este evento.'
            : 'Ya registraste tu asistencia para este evento previamente.',
      );
    }

    final newAttendee = EventAttendeeModel(
      id: 'att_${currentUser.id}_${DateTime.now().millisecondsSinceEpoch}',
      userId: currentUser.id,
      userName: currentUser.fullName,
      userEmail: safeEmail,
      userPosition: currentUser.position,
      userDepartment: currentUser.officeLocation,
      documentNumber: currentUser.documentNumber,
      phoneNumber: currentUser.phoneNumber,
      isExternal: false,
      shift: shift,
      registeredAt: DateTime.now(),
      notes: null,
    );

    final updatedAttendees =
        List<EventAttendeeModel>.from(targetEvent.attendees)
          ..insert(0, newAttendee);
    final updatedEvent = targetEvent.copyWith(
      attendees: updatedAttendees,
      attendeesCount:
          max(targetEvent.attendeesCount + 1, updatedAttendees.length),
    );

    list[idx] = updatedEvent;
    eventsNotifier.value = list;
    await _saveToLocalCache(list, force: true);

    // Encolar para auto-sincronizar con el servidor en cuanto haya red
    await _queueOfflineEventAttendance(eventId, newAttendee);

    return updatedEvent;
  }

  static Future<void> _queueOfflineCreatedEvent(EventModel event) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final currentList = prefs.getStringList(_pendingOfflineEventsKey) ?? [];
      final encoded = jsonEncode(event.toJson());
      if (!currentList.contains(encoded)) {
        currentList.add(encoded);
        await prefs.setStringList(_pendingOfflineEventsKey, currentList);
      }
    } catch (e) {
      debugPrint('Error encolando evento offline: $e');
    }
  }

  static Future<Set<String>> _getPendingOfflineEventIds() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final pending =
          prefs.getStringList(_pendingOfflineEventsKey) ?? const <String>[];
      return pending
          .map((raw) {
            try {
              final decoded = jsonDecode(raw);
              return decoded is Map ? decoded['id']?.toString() ?? '' : '';
            } catch (_) {
              return '';
            }
          })
          .where((id) => id.isNotEmpty)
          .toSet();
    } catch (_) {
      return <String>{};
    }
  }

  static Future<void> _replaceQueuedOfflineEvent(EventModel event) async {
    final prefs = await SharedPreferences.getInstance();
    final pending = prefs.getStringList(_pendingOfflineEventsKey) ?? [];
    var found = false;
    final updated = pending.map((raw) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map && decoded['id']?.toString() == event.id) {
          found = true;
          return jsonEncode(event.toJson());
        }
      } catch (_) {}
      return raw;
    }).toList();
    if (!found) {
      updated.add(jsonEncode(event.toJson()));
    }
    await prefs.setStringList(_pendingOfflineEventsKey, updated);
  }

  static Future<void> _queueOfflineEventAttendance(
      String eventId, EventAttendeeModel attendee) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final currentList =
          prefs.getStringList(_pendingOfflineAttendeesKey) ?? [];
      final item = {
        'event_id': eventId,
        'operator_id': StorageService.currentUser?.id,
        'attendee': attendee.toJson(),
      };
      currentList.add(jsonEncode(item));
      await prefs.setStringList(_pendingOfflineAttendeesKey, currentList);
    } catch (e) {
      debugPrint('Error encolando asistencia de evento offline: $e');
    }
  }

  static bool _isSyncingEvents = false;

  /// Sincroniza eventos creados y asistencias pendientes cuando hay conexión a Internet
  static Future<void> syncPendingEventData() async {
    if (_isSyncingEvents ||
        !ConnectivityService.isOnline ||
        StorageService.currentUser == null) {
      return;
    }
    _isSyncingEvents = true;
    try {
      final prefs = await SharedPreferences.getInstance();

      // 1. Sincronizar eventos creados offline
      final pendingEvents = prefs.getStringList(_pendingOfflineEventsKey) ?? [];
      if (pendingEvents.isNotEmpty) {
        final List<String> remainingEvents = [];
        for (final raw in pendingEvents) {
          try {
            final json = jsonDecode(raw);
            if (json['created_by_id'] != StorageService.currentUser?.id) {
              remainingEvents.add(raw);
              continue;
            }
            final response = await _postEventWithModalityFallback({
              'title': json['title'],
              'description': json['description'],
              'location': json['location'],
              'start_date': json['start_date'] ?? json['startDate'],
              'end_date': json['end_date'] ?? json['endDate'],
              'type': json['type'],
              if (json['modality'] != null) 'modality': json['modality'],
              'requires_attendance': json['requires_attendance'] ??
                  json['requiresAttendance'] ??
                  true,
              'qr_code': json['qr_code'] ?? json['qrCode'],
              if (json['created_by_name'] != null)
                'created_by_name': json['created_by_name'],
              if (json['custom_type'] != null)
                'custom_type': json['custom_type'],
              if (json['organizational_unit'] != null)
                'organizational_unit': json['organizational_unit'],
              if (json['shifts'] != null) 'shifts': json['shifts'],
              if (json['image_url'] != null) 'image_url': json['image_url'],
            });
            final responseMap = response is Map<String, dynamic>
                ? response
                : response is Map
                    ? Map<String, dynamic>.from(response)
                    : null;
            final eventMap = responseMap?['data'] is Map
                ? Map<String, dynamic>.from(responseMap!['data'] as Map)
                : responseMap;
            if (eventMap == null || eventMap['id'] == null) {
              throw ApiException(
                  'El servidor no devolvió el evento sincronizado.', 502);
            }

            var syncedEvent = EventModel.fromJson(eventMap);
            final modality =
                EventModality.fromString(json['modality']?.toString());
            if (syncedEvent.modality == null && modality != null) {
              syncedEvent = syncedEvent.copyWith(modality: modality);
              await _saveModalityOverride(syncedEvent.id, modality);
            }
            final localId = json['id']?.toString() ?? '';
            final localImage = json['image_url'] ?? json['imageUrl'];
            if ((syncedEvent.imageUrl == null ||
                    syncedEvent.imageUrl!.isEmpty) &&
                localImage is String &&
                localImage.isNotEmpty) {
              syncedEvent = syncedEvent.copyWith(imageUrl: localImage);
            }
            final localEvent = eventsNotifier.value
                .where((item) => item.id == localId)
                .firstOrNull;
            if (localEvent != null && localEvent.attendees.isNotEmpty) {
              syncedEvent = syncedEvent.copyWith(
                attendees: localEvent.attendees,
                attendeesCount:
                    max(syncedEvent.attendeesCount, localEvent.attendeesCount),
              );
            }
            final current = List<EventModel>.from(eventsNotifier.value)
              ..removeWhere(
                  (item) => item.id == localId || item.id == syncedEvent.id)
              ..insert(0, syncedEvent);
            eventsNotifier.value = current;
            await _saveToLocalCache(current, force: true);

            // Las asistencias registradas offline deben apuntar al ID real
            // asignado por el servidor, no al ID temporal del teléfono.
            if (localId.isNotEmpty && localId != syncedEvent.id) {
              final queuedAttendees =
                  prefs.getStringList(_pendingOfflineAttendeesKey) ?? [];
              final remappedAttendees = queuedAttendees.map((queuedRaw) {
                try {
                  final item = jsonDecode(queuedRaw);
                  if (item is Map && item['event_id']?.toString() == localId) {
                    item['event_id'] = syncedEvent.id;
                    return jsonEncode(item);
                  }
                } catch (_) {}
                return queuedRaw;
              }).toList();
              await prefs.setStringList(
                  _pendingOfflineAttendeesKey, remappedAttendees);
            }

            final knownIds = prefs.getStringList(_knownEventIdsKey) ?? [];
            if (!knownIds.contains(syncedEvent.id)) {
              knownIds.add(syncedEvent.id);
              await prefs.setStringList(_knownEventIdsKey, knownIds);
            }
            debugPrint(
                '[EventSync] Evento $localId sincronizado al backend como ${syncedEvent.id}.');
          } catch (e) {
            remainingEvents.add(raw);
            debugPrint('[EventSync] No se pudo subir evento offline: $e');
          }
        }
        await prefs.setStringList(_pendingOfflineEventsKey, remainingEvents);
      }

      // 2. Sincronizar asistencias a eventos creadas offline
      final pendingAttendees =
          prefs.getStringList(_pendingOfflineAttendeesKey) ?? [];
      if (pendingAttendees.isNotEmpty) {
        final List<String> remainingAttendees = [];
        for (final raw in pendingAttendees) {
          try {
            final item = jsonDecode(raw);
            final eventId = item['event_id'];
            if (item['operator_id'] != null &&
                item['operator_id'] != StorageService.currentUser?.id) {
              remainingAttendees.add(raw);
              continue;
            }
            final att = item['attendee'];
            final attEmail =
                (att['user_email'] ?? att['userEmail'] ?? '').toString().trim();
            final time = DateTime.tryParse(
                (att['registered_at'] ?? att['registeredAt'] ?? '').toString());
            final name =
                (att['user_name'] ?? att['userName'] ?? '').toString().trim();
            if (!attEmail.contains('@') || time == null || name.isEmpty) {
              remainingAttendees.add(raw);
              continue;
            }
            final response = await ApiClient.post(
              ApiConfig.eventRegisterAttendance(eventId),
              body: {
                'user_id': att['user_id'] ?? att['userId'] ?? '',
                'user_name': name,
                'user_email': attEmail,
                'document_number':
                    att['document_number'] ?? att['documentNumber'] ?? '',
                'phone_number': att['phone_number'] ?? att['phoneNumber'] ?? '',
                'user_position':
                    att['user_position'] ?? att['userPosition'] ?? '',
                'user_department':
                    att['user_department'] ?? att['userDepartment'] ?? '',
                'is_external': att['is_external'] ?? att['isExternal'] ?? false,
                if (selectionValue(att['shift']) case final String shift)
                  'shift': shift,
                if (selectionValue(att['gender']) case final String gender)
                  'gender': gender,
                if (att['age'] != null) 'age': att['age'],
                if (att['career'] != null) 'career': att['career'],
                if (att['institution'] != null)
                  'institution': att['institution'],
                if (att['notes'] != null) 'notes': att['notes'],
                'registered_at': time.toUtc().toIso8601String(),
              },
            );
            if (response is! Map<String, dynamic> ||
                response['id'] != eventId) {
              throw ApiException('El servidor no confirmó el registro.', 502);
            }
            _updateLocalList(EventModel.fromJson(response));
            await _saveToLocalCache(eventsNotifier.value, force: true);
            debugPrint(
                '[EventSync] Asistencia de participante ${att['user_name']} sincronizada con éxito.');
          } catch (e) {
            remainingAttendees.add(raw);
            debugPrint(
                '[EventSync] No se pudo sincronizar asistencia a evento: $e');
          }
        }
        await prefs.setStringList(
            _pendingOfflineAttendeesKey, remainingAttendees);
      }
    } catch (e) {
      debugPrint('Error en syncPendingEventData: $e');
    } finally {
      _isSyncingEvents = false;
    }
  }

  /// Obtiene los gestores asignados al evento
  static Future<List<Map<String, dynamic>>> getEventManagers(
      String eventId) async {
    try {
      final response = await ApiClient.get(ApiConfig.eventManagers(eventId));
      if (response != null && response is List) {
        return response.whereType<Map<String, dynamic>>().toList();
      }
    } catch (e) {
      debugPrint('Error obteniendo gestores de evento: $e');
    }
    return [];
  }

  static Future<void> setManagerAssignment(String eventId, String userId,
      {required bool assigned}) async {
    if (StorageService.currentUser?.isAdminEvento != true) {
      throw ApiException(
          'Solo un administrador puede modificar asignaciones.', 403);
    }
    final response = assigned
        ? await ApiClient.post(ApiConfig.eventManagers(eventId),
            body: {'user_id': userId})
        : await ApiClient.delete(ApiConfig.eventRemoveManager(eventId, userId));
    if (response is! Map<String, dynamic> ||
        response['id'] != eventId ||
        (!response.containsKey('manager_ids') &&
            !response.containsKey('managerIds'))) {
      throw ApiException('El servidor no confirmó la asignación.', 502);
    }
    final updated = EventModel.fromJson(response);
    if (updated.assignedTo(userId) != assigned) {
      throw ApiException('El servidor devolvió una asignación diferente.', 502);
    }
    _updateLocalList(updated);
    await _saveToLocalCache(eventsNotifier.value, force: true);
  }

  // --- Helpers de Caché Local ---

  static DateTime? _lastSaveTime;

  static Future<void> _saveToLocalCache(List<EventModel> events,
      {bool force = false}) async {
    final now = DateTime.now();
    if (!force &&
        _lastSaveTime != null &&
        now.difference(_lastSaveTime!).inSeconds < 4) {
      // Evitar saturar el disco con I/O repetitivo durante sondeos en vivo
      return;
    }
    _lastSaveTime = now;
    try {
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode(events.map((e) => e.toJson()).toList());
      await prefs.setString(_localEventsKey, encoded);
    } catch (e) {
      debugPrint('Error guardando eventos en caché: $e');
    }
  }

  static Future<List<EventModel>> _loadFromLocalCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final str = prefs.getString(_localEventsKey);
      if (str != null && str.isNotEmpty) {
        final decoded = jsonDecode(str);
        if (decoded is List) {
          return decoded
              .whereType<Map<String, dynamic>>()
              .where((json) => json['created_by_id'] != 'SYNC')
              .map((json) => EventModel.fromJson(json))
              .toList();
        }
      }
    } catch (e) {
      debugPrint('Error cargando eventos desde caché: $e');
    }
    return [];
  }

  static bool _isModalityRejected(ApiException e) =>
      e.statusCode == 400 && e.message.toLowerCase().contains('modality');

  static Duration _mutationTimeoutForPayload(Map<String, dynamic> payload) {
    final image = payload['image_url']?.toString() ?? '';
    return image.isNotEmpty
        ? const Duration(seconds: 60)
        : const Duration(seconds: 30);
  }

  static Future<dynamic> _postEventWithModalityFallback(
      Map<String, dynamic> payload) async {
    final timeout = _mutationTimeoutForPayload(payload);
    try {
      return await ApiClient.post(
        ApiConfig.eventsAll,
        body: payload,
        timeout: timeout,
      );
    } on ApiException catch (e) {
      if (_isModalityRejected(e) && payload.containsKey('modality')) {
        final fallback = Map<String, dynamic>.from(payload)..remove('modality');
        return await ApiClient.post(
          ApiConfig.eventsAll,
          body: fallback,
          timeout: timeout,
        );
      }
      rethrow;
    }
  }

  static Future<dynamic> _patchEventWithModalityFallback(
      String url, Map<String, dynamic> payload) async {
    final timeout = _mutationTimeoutForPayload(payload);
    try {
      return await ApiClient.patch(url, body: payload, timeout: timeout);
    } on ApiException catch (e) {
      if (_isModalityRejected(e) && payload.containsKey('modality')) {
        final fallback = Map<String, dynamic>.from(payload)..remove('modality');
        return await ApiClient.patch(url, body: fallback, timeout: timeout);
      }
      rethrow;
    }
  }

  static Future<Map<String, EventModality>> _loadModalityOverrides() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_modalityOverridesKey);
      if (raw == null || raw.isEmpty) return const {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final result = <String, EventModality>{};
      decoded.forEach((key, value) {
        final modality = EventModality.fromString(value?.toString());
        if (key != null && modality != null) {
          result[key.toString()] = modality;
        }
      });
      return result;
    } catch (_) {
      return const {};
    }
  }

  static Future<void> _saveModalityOverride(
      String eventId, EventModality modality) async {
    if (eventId.trim().isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final current = Map<String, String>.from(
        (jsonDecode(prefs.getString(_modalityOverridesKey) ?? '{}') as Map)
            .map((k, v) => MapEntry(k.toString(), v.toString())),
      );
      current[eventId] = modality.name;
      await prefs.setString(_modalityOverridesKey, jsonEncode(current));
    } catch (_) {}
  }
}
