import '../../widgets/app_snack_bar.dart';
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../models/event_model.dart';
import '../../models/user_model.dart';
import '../../services/connectivity_service.dart';
import '../../services/event_qr_code.dart';
import '../../services/event_service.dart';
import '../../services/storage_service.dart';
import '../../services/theme_service.dart';
import 'event_detail_screen.dart';

class EventQrGeneratorScreen extends StatefulWidget {
  const EventQrGeneratorScreen({super.key, this.initialEventId});

  final String? initialEventId;

  @override
  State<EventQrGeneratorScreen> createState() => _EventQrGeneratorScreenState();
}

class _EventQrGeneratorScreenState extends State<EventQrGeneratorScreen> {
  static const _shareChannel = MethodChannel('pe.gob.iiap.attendance/qr_share');
  static const _rotation = Duration(seconds: 30);

  String? _selectedId;
  EventQrCode _code = EventQrCode();
  Timer? _timer;
  bool _loadingCount = false;
  bool _loadingEvents = false;
  bool _sharing = false;
  String? _confirmedCountId;

  UserModel? get _admin {
    final user = StorageService.currentUser;
    return user?.isAdminEvento == true ? user : null;
  }

  List<EventModel> get _events {
    final user = _admin;
    if (user == null) return const [];
    return EventQrCode.eligibleEvents(
      EventService.eventsNotifier.value,
      user,
      DateTime.now(),
    );
  }

  EventModel? _selectedFrom(List<EventModel> events) =>
      events.where((event) => event.id == _selectedId).firstOrNull;

  @override
  void initState() {
    super.initState();
    _selectedId = widget.initialEventId ?? _events.firstOrNull?.id;
    EventService.eventsNotifier.addListener(_syncSelection);
    StorageService.currentUserNotifier.addListener(_syncSelection);
    ConnectivityService.isOnlineNotifier.addListener(_connectionChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncSelection();
      if (_events.isEmpty) {
        _reloadEvents();
      }
    });
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      _syncSelection(refreshCount: true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    EventService.eventsNotifier.removeListener(_syncSelection);
    StorageService.currentUserNotifier.removeListener(_syncSelection);
    ConnectivityService.isOnlineNotifier.removeListener(_connectionChanged);
    super.dispose();
  }

  Future<void> _reloadEvents() async {
    if (_loadingEvents || _admin == null || !ConnectivityService.isOnline) {
      return;
    }
    setState(() => _loadingEvents = true);
    try {
      await EventService.getEvents(forceRefresh: true);
    } catch (error) {
      debugPrint('No se pudo actualizar la agenda de eventos: $error');
      _showMessage('No se pudo actualizar la agenda. Inténtalo de nuevo.');
    } finally {
      if (mounted) setState(() => _loadingEvents = false);
    }
  }

  void _connectionChanged() {
    if (!ConnectivityService.isOnline) _confirmedCountId = null;
    if (ConnectivityService.isOnline && _events.isEmpty && _admin != null) {
      _reloadEvents();
    }
    _syncSelection(refreshCount: true);
  }

  void _syncSelection({bool refreshCount = false}) {
    final events = _events;
    final previous = _selectedId;
    final next = _selectedFrom(events)?.id ?? events.firstOrNull?.id;
    setState(() {
      if (next != null && next != previous) {
        _selectedId = next;
        _confirmedCountId = null;
        _code = EventQrCode();
      } else if (DateTime.now().difference(_code.issuedAt) >= _rotation) {
        _code = EventQrCode();
      }
    });
    if (next != null &&
        (refreshCount || next != previous || _confirmedCountId == null)) {
      _refreshAttendees(next);
    }
  }

  Future<void> _refreshAttendees(String eventId) async {
    if (_loadingCount || !ConnectivityService.isOnline) return;
    _loadingCount = true;
    try {
      final event = await EventService.getEventById(eventId);
      if (!mounted || _selectedId != eventId || !ConnectivityService.isOnline) {
        return;
      }
      setState(() {
        _confirmedCountId = event?.id == eventId ? eventId : null;
      });
    } finally {
      _loadingCount = false;
    }
  }

  void _selectEvent(String? id) {
    if (id == null || id == _selectedId) return;
    setState(() {
      _selectedId = id;
      _confirmedCountId = null;
      _code = EventQrCode();
    });
    _refreshAttendees(id);
  }

  String _eventLabel(EventModel event) {
    final modality = event.displayModality;
    return modality == null
        ? event.title
        : '${event.title} · ${modality.label}';
  }

  String _scheduleLabel(BuildContext context, EventModel event) {
    final labels = MaterialLocalizations.of(context);
    final now = DateTime.now();
    String day(DateTime date) =>
        DateUtils.isSameDay(date, now) ? 'Hoy' : labels.formatShortDate(date);
    String time(DateTime date) => labels.formatTimeOfDay(
          TimeOfDay.fromDateTime(date),
          alwaysUse24HourFormat: true,
        );
    final starts = '${day(event.startDate)} · ${time(event.startDate)}';
    final ends = DateUtils.isSameDay(event.startDate, event.endDate)
        ? time(event.endDate)
        : '${day(event.endDate)} · ${time(event.endDate)}';
    return [
      '$starts – $ends',
      if (event.location.trim().isNotEmpty) event.location,
    ].join(' · ');
  }

  Future<void> _share(EventModel event, String payload) async {
    if (_sharing) return;
    setState(() => _sharing = true);
    try {
      const size = 1024;
      const padding = 72.0;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)
        ..drawColor(Colors.white, BlendMode.src)
        ..translate(padding, padding);
      QrPainter(
        data: payload,
        version: QrVersions.auto,
        errorCorrectionLevel: QrErrorCorrectLevel.M,
        gapless: true,
      ).paint(canvas, const Size.square(size - padding * 2));
      final picture = recorder.endRecording();
      final image = await picture.toImage(size, size);
      picture.dispose();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (png == null) throw StateError('No se pudo preparar la imagen QR.');
      if (!mounted || _selectedFrom(_events)?.id != event.id) return;
      await _shareChannel.invokeMethod<void>('shareQrImage', {
        'image': png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
        'fileName': 'evento_${event.id}.png',
        'text': 'Código QR de asistencia · ${event.title}',
      });
    } on MissingPluginException {
      try {
        await Clipboard.setData(ClipboardData(text: payload));
        _showMessage('Código del evento copiado.');
      } catch (_) {
        _showMessage('No se pudo copiar el código QR.');
      }
    } catch (_) {
      _showMessage('No se pudo compartir el código QR. Inténtalo nuevamente.');
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(AppSnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final events = _events;
    final event = _selectedFrom(events);
    final active = event != null && !event.startDate.isAfter(DateTime.now());
    final accent = ThemeService.primaryColor(context);
    final canAccess = _admin != null;
    final compactHeader = MediaQuery.sizeOf(context).width < 350 ||
        MediaQuery.textScalerOf(context).scale(18) > 22;
    final payload = event == null
        ? null
        : _code.payloadFor(
            event,
            shift: EventQrCode.defaultShiftFor(event, _code.issuedAt),
          );

    return Scaffold(
      backgroundColor: ThemeService.scaffoldBg(context),
      appBar: AppBar(
        backgroundColor: ThemeService.scaffoldBg(context),
        surfaceTintColor: Colors.transparent,
        toolbarHeight: compactHeader
            ? math.max(56.0, MediaQuery.textScalerOf(context).scale(48))
            : 56,
        title: const Text(
          'Generar QR de evento',
          maxLines: 2,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        actions: [
          if (event != null && !compactHeader)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: _statusBadge(context, active: active),
            ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            if (!canAccess) return;
            await _reloadEvents();
            if (!mounted) return;
            final selected = _selectedFrom(_events);
            if (selected != null) await _refreshAttendees(selected.id);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(12, 18, 12, 24),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 540),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Evento seleccionado',
                              style: Theme.of(context).textTheme.labelLarge,
                            ),
                          ),
                          if (event != null && compactHeader) ...[
                            const SizedBox(width: 8),
                            _statusBadge(context, active: active),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<String>(
                        key: ValueKey(event?.id),
                        initialValue: event?.id,
                        isExpanded: true,
                        itemHeight: null,
                        borderRadius: BorderRadius.circular(18),
                        selectedItemBuilder: (context) => [
                          for (final option in events)
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(
                                _eventLabel(option),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        hint: Text(_loadingEvents
                            ? 'Cargando eventos…'
                            : 'Selecciona un evento'),
                        decoration: InputDecoration(
                          prefixIcon: Icon(Icons.event_outlined, color: accent),
                          filled: true,
                          fillColor: ThemeService.cardBg(context),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(22),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(22),
                            borderSide: BorderSide(
                              color: ThemeService.cardBorder(context),
                            ),
                          ),
                        ),
                        items: [
                          for (final option in events)
                            DropdownMenuItem(
                              value: option.id,
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 8),
                                child: Text(_eventLabel(option)),
                              ),
                            ),
                        ],
                        onChanged:
                            events.isEmpty || _sharing ? null : _selectEvent,
                      ),
                      const SizedBox(height: 20),
                      if (event == null)
                        _emptyCard(context, canAccess: canAccess)
                      else ...[
                        _qrCard(context, event, payload!),
                        const SizedBox(height: 18),
                        _attendeesCard(context, event),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusBadge(BuildContext context, {required bool active}) {
    final color = active
        ? const Color(0xFF075B37)
        : Theme.of(context).colorScheme.onSurface;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: active
            ? const Color(0xFFD1F4E3)
            : ThemeService.containerColor(context),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 7, color: color),
          const SizedBox(width: 5),
          Text(
            active ? 'Activo' : 'Programado',
            style: TextStyle(color: color, fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _emptyCard(BuildContext context, {required bool canAccess}) {
    final online = ConnectivityService.isOnline;
    final message = !canAccess
        ? 'Solo los administradores de eventos y del IIAP pueden generar estos códigos.'
        : _loadingEvents
            ? 'Consultando la agenda de eventos…'
            : !online
                ? 'Estás sin conexión y no hay eventos guardados disponibles.'
                : EventService.eventsServerConfirmedNotifier.value == true
                    ? 'No hay eventos vigentes con asistencia habilitada.'
                    : 'No se pudo confirmar la agenda de eventos.';

    return _card(
      context,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_loadingEvents)
            const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          Text(message, textAlign: TextAlign.center),
          if (canAccess && online && !_loadingEvents)
            TextButton.icon(
              onPressed: _reloadEvents,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Actualizar eventos'),
            ),
        ],
      ),
    );
  }

  Widget _qrCard(BuildContext context, EventModel event, String payload) {
    final colors = Theme.of(context).colorScheme;
    final accent = ThemeService.primaryColor(context);
    final onAccent =
        ThemeData.estimateBrightnessForColor(accent) == Brightness.dark
            ? Colors.white
            : const Color(0xFF102027);
    return _card(
      context,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            event.title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 5),
          Text(
            _scheduleLabel(context, event),
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
          ),
          const SizedBox(height: 20),
          Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 254),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: ThemeService.containerColor(context),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: ThemeService.cardBorder(context)),
              ),
              child: AspectRatio(
                aspectRatio: 1,
                child: QrImageView(
                  key: ValueKey(payload),
                  data: payload,
                  version: QrVersions.auto,
                  errorCorrectionLevel: QrErrorCorrectLevel.M,
                  backgroundColor: Colors.white,
                  padding: const EdgeInsets.all(18),
                  semanticsLabel: 'Código QR de asistencia de ${event.title}',
                  errorStateBuilder: (_, error) => const Center(
                    child: Text('No se pudo generar el código QR.'),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color:
                  ThemeService.containerColor(context).withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text('QR-${_code.reference}',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(
                      event.displayModality?.label ?? 'Modalidad sin definir'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _sharing
                ? null
                : () {
                    setState(() => _code = EventQrCode());
                    _showMessage('Código QR regenerado.');
                  },
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Regenerar código QR'),
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: onAccent,
              minimumSize: const Size(0, 50),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _sharing ? null : () => _share(event, payload),
            icon: const Icon(Icons.share_outlined, size: 18),
            label: Text(_sharing ? 'Preparando código…' : 'Compartir código'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50)),
          ),
        ],
      ),
    );
  }

  Widget _attendeesCard(BuildContext context, EventModel event) {
    final count = math.max(event.attendeesCount, event.attendees.length);
    final accent = ThemeService.primaryColor(context);
    final label = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$count ${count == 1 ? 'asistente' : 'asistentes'}',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        Text(
          _confirmedCountId == event.id
              ? 'Validados en este evento'
              : 'Según los registros disponibles',
          style: const TextStyle(fontSize: 12),
        ),
      ],
    );
    final detailsButton = TextButton(
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => EventDetailScreen(event: event),
        ),
      ),
      style: TextButton.styleFrom(
        backgroundColor:
            ThemeService.containerColor(context).withValues(alpha: 0.45),
      ),
      child: const Text('Ver evento', textAlign: TextAlign.center),
    );
    return _card(
      context,
      LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth <
              MediaQuery.textScalerOf(context).scale(250);
          final row = Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: ThemeService.containerColor(context),
                child: Icon(Icons.groups_outlined, size: 19, color: accent),
              ),
              const SizedBox(width: 10),
              Expanded(child: label),
              if (!compact) detailsButton,
            ],
          );
          if (!compact) return row;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [row, const SizedBox(height: 8), detailsButton],
          );
        },
      ),
    );
  }

  Widget _card(BuildContext context, Widget child) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: ThemeService.cardBg(context),
          border: Border.all(color: ThemeService.cardBorder(context)),
          borderRadius: BorderRadius.circular(22),
        ),
        child: child,
      );
}
