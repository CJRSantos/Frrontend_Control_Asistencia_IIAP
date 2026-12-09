import 'package:flutter/material.dart';
import '../models/attendance_model.dart';
import '../services/theme_service.dart';
import '../services/wallpaper_service.dart';

class ShiftJourneyCard extends StatelessWidget {
  final ShiftJourneyRecord journey;
  final bool showUserName;
  final VoidCallback? onEdit;

  const ShiftJourneyCard({
    super.key,
    required this.journey,
    this.showUserName = false,
    this.onEdit,
  });

  String _formatTime(DateTime? dt) {
    if (dt == null) return '—';
    final local = dt.toLocal();
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final ampm = local.hour >= 12 ? 'PM' : 'AM';
    return '${hour.toString().padLeft(2, '0')}:$minute $ampm';
  }

  String _formatDateWithDay(String dateStr) {
    try {
      final parts = dateStr.split('-');
      if (parts.length == 3) {
        final y = int.parse(parts[0]);
        final m = int.parse(parts[1]);
        final d = int.parse(parts[2]);
        final dt = DateTime(y, m, d);
        const days = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];
        const months = ['Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun', 'Jul', 'Ago', 'Set', 'Oct', 'Nov', 'Dic'];
        final dayName = days[dt.weekday - 1];
        final monthName = months[m - 1];
        return '$dayName, $d $monthName';
      }
    } catch (_) {}
    return dateStr;
  }

  String? _calculateDuration(DateTime? start, DateTime? end) {
    if (start == null || end == null) return null;
    final diff = end.difference(start);
    if (diff.isNegative) return null;
    final hours = diff.inHours;
    final minutes = diff.inMinutes % 60;
    if (hours == 0) return '${minutes}m';
    if (minutes == 0) return '${hours}h';
    return '${hours}h ${minutes}m';
  }

  Color _cardBg(BuildContext context) {
    final hasWallpaper = WallpaperService.currentWallpaper.hasWallpaper;
    return hasWallpaper
        ? ThemeService.cardBg(context).withValues(alpha: 0.85)
        : ThemeService.cardBg(context);
  }

  Color _innerBoxBg(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final base = _cardBg(context);
    final tint = ThemeService.containerColor(context).withValues(
      alpha: isDark ? 0.34 : 0.52,
    );
    return Color.alphaBlend(tint, base);
  }

  Widget _buildNeutralTag(BuildContext context, String label) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = ThemeService.primaryColor(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: _innerBoxBg(context),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: ThemeService.cardBorder(context),
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: isDark ? accent : Color.lerp(accent, Colors.black, 0.28)!,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final isMorning = journey.shift == AttendanceShift.MORNING;

    final checkIn = journey.checkIn;
    final checkOut = journey.checkOut;

    // Estado de la salida
    final hasExit = checkOut != null;
    final now = DateTime.now();
    final todayStr = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final isPastDay = journey.workDate.compareTo(todayStr) < 0;

    // Horas de salida de referencia: Mañana 13:00 (780m), Tarde 18:30 (1110m)
    final nowMinutes = now.hour * 60 + now.minute;
    final scheduledExitMins = isMorning ? 13 * 60 : 18 * 60 + 30;
    final isPastExitTime = journey.workDate == todayStr ? nowMinutes >= scheduledExitMins : true;

    final isMissingCheckout = !hasExit && (isPastDay || isPastExitTime);
    final durationStr = (checkIn != null && checkOut != null)
        ? _calculateDuration(checkIn.timestamp, checkOut.timestamp)
        : null;

    final String? observation = checkIn?.observation ?? checkOut?.observation;
    final accentColor = ThemeService.primaryColor(context);
    final cardBorderColor = ThemeService.cardBorder(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: _cardBg(context),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: cardBorderColor,
          width: 1,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onEdit,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ==========================================
                // CABECERA 100% RESPONSIVA: TURNO + FECHA + BADGE ESTADO
                // ==========================================
                Row(
                  children: [
                    // Pill de Turno compacto (Mañana o Tarde)
                    _buildNeutralTag(
                        context, isMorning ? 'Mañana' : 'Tarde'),
                    const SizedBox(width: 6),

                    // Fecha con icono calendario con ajuste elástico
                    Expanded(
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _formatDateWithDay(journey.workDate),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),

                    _buildNeutralTag(context, hasExit ? 'Completado' : (isMissingCheckout ? 'Sin salida' : 'En curso')),
                  ],
                ),

                // ==========================================
                // VISTA SUPERVISOR: NOMBRE Y DNI DEL USUARIO
                // ==========================================
                if (showUserName && journey.userName != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5.5),
                    decoration: BoxDecoration(
                      color: _innerBoxBg(context),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: cardBorderColor.withValues(alpha: 0.72),
                      ),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 11,
                          backgroundColor: accentColor.withValues(alpha: 0.15),
                          child: Text(
                            journey.userName!.isNotEmpty ? journey.userName![0].toUpperCase() : 'U',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.bold,
                              color: accentColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            journey.userName!,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                              color: isDark ? Colors.white : const Color(0xFF0F172A),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (journey.userDocument != null && journey.userDocument!.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: ThemeService.containerColor(context).withValues(alpha: isDark ? 0.42 : 0.58),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'DNI ${journey.userDocument}',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                color: ThemeService.subtextColor(context),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 11),

                // ==========================================
                // FILA DE ENTRADA Y SALIDA 100% RESPONSIVA Y SIN DESBORDAMIENTO
                // ==========================================
                Row(
                  children: [
                    // --------------------------------------
                    // TARJETA DE ENTRADA
                    // --------------------------------------
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8.5, vertical: 8),
                        decoration: BoxDecoration(
                          color: _innerBoxBg(context),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: cardBorderColor.withValues(alpha: 0.72),
                            width: 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'ENTRADA',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: accentColor,
                                    letterSpacing: 0.25,
                                  ),
                                ),
                                if (checkIn != null)
                                  Flexible(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
                                      decoration: BoxDecoration(
                                        color: _innerBoxBg(context),
                                        borderRadius: BorderRadius.circular(5),
                                        border: Border.all(
                                          color: cardBorderColor,
                                        ),
                                      ),
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          checkIn.status == AttendanceStatus.ON_TIME
                                              ? 'A tiempo'
                                              : checkIn.status == AttendanceStatus.RECORDED
                                                  ? 'Registrada'
                                                  : 'Tardanza',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            color: accentColor,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                _formatTime(checkIn?.timestamp),
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                  color: isDark ? Colors.white : const Color(0xFF0F172A),
                                  letterSpacing: -0.3,
                                ),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              checkIn != null
                                  ? (checkIn.isManual ? 'Manual' : 'QR')
                                  : 'Sin registro',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 7),

                    // --------------------------------------
                    // TARJETA DE SALIDA
                    // --------------------------------------
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8.5, vertical: 8),
                        decoration: BoxDecoration(
                          color: _innerBoxBg(context),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: cardBorderColor.withValues(alpha: 0.72),
                            width: 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'SALIDA',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: accentColor,
                                    letterSpacing: 0.25,
                                  ),
                                ),
                                Flexible(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
                                    decoration: BoxDecoration(
                                      color: _innerBoxBg(context),
                                      borderRadius: BorderRadius.circular(5),
                                      border: Border.all(
                                        color: cardBorderColor,
                                      ),
                                    ),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        hasExit ? 'Registrada' : (isMissingCheckout ? 'Pendiente' : 'En curso'),
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: accentColor,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 7),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                hasExit ? _formatTime(checkOut.timestamp) : '—',
                                style: TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w900,
                                  color: hasExit
                                      ? (isDark ? Colors.white : const Color(0xFF0F172A))
                                      : (isDark ? const Color(0xFF64748B) : const Color(0xFF94A3B8)),
                                  letterSpacing: -0.3,
                                ),
                              ),
                            ),
                            const SizedBox(height: 3.5),
                            Text(
                              hasExit
                                  ? (checkOut.isManual ? 'Manual' : 'QR')
                                  : (isMissingCheckout ? 'Sin marcar' : 'Por marcar'),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                // ==========================================
                // BANNER INFORMATIVO INFERIOR: DURACIÓN O ALERTA
                // ==========================================
                if (durationStr != null) ...[
                  Container(
                    margin: const EdgeInsets.only(top: 10),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5.5),
                    decoration: BoxDecoration(
                      color: _innerBoxBg(context),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: cardBorderColor,
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Tiempo trabajado: $durationStr',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: accentColor,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else if (isMissingCheckout) ...[
                  Container(
                    margin: const EdgeInsets.only(top: 10),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5.5),
                    decoration: BoxDecoration(
                      color: _innerBoxBg(context),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: cardBorderColor,
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Salida no registrada al cierre del turno programado.',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? accentColor
                                  : accentColor,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // ==========================================
                // OBSERVACIÓN O JUSTIFICACIÓN SI EXISTE
                // ==========================================
                if (observation != null && observation.trim().isNotEmpty) ...[
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: _innerBoxBg(context),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            observation,
                            style: TextStyle(
                              fontSize: 11,
                              fontStyle: FontStyle.italic,
                              color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
