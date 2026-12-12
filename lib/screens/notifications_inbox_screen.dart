import 'package:flutter/material.dart';
import '../services/notification_service.dart';
import '../services/theme_service.dart';

class NotificationsInboxScreen extends StatefulWidget {
  const NotificationsInboxScreen({super.key});

  @override
  State<NotificationsInboxScreen> createState() =>
      _NotificationsInboxScreenState();
}

class _NotificationsInboxScreenState extends State<NotificationsInboxScreen> {
  List<Map<String, dynamic>> _entries = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadEntries();
  }

  Future<void> _loadEntries() async {
    final entries = await NotificationService.getInbox();
    if (!mounted) return;
    setState(() {
      _entries = entries;
      _isLoading = false;
    });
  }

  Future<void> _markAllRead() async {
    await NotificationService.markAllInboxRead();
    await _loadEntries();
  }

  Future<void> _markRead(Map<String, dynamic> entry) async {
    if (entry['read'] == true) return;
    await NotificationService.markInboxRead('${entry['key']}');
    if (!mounted) return;
    setState(() => entry['read'] = true);
  }

  String _formatDate(DateTime date) {
    final local = date.toLocal();
    final day = local.day.toString().padLeft(2, '0');
    final month = local.month.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$day/$month/${local.year} · $hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : const Color(0xFF111827);
    final mutedColor =
        isDark ? const Color(0xFFB3C0C8) : const Color(0xFF64748B);
    final borderColor = ThemeService.cardBorder(context);
    final primary = ThemeService.primaryColor(context);
    final unreadCount = _entries.where((entry) => entry['read'] != true).length;

    return Scaffold(
      backgroundColor: ThemeService.scaffoldBg(context),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              height: 72,
              padding: const EdgeInsets.symmetric(horizontal: 13),
              decoration: BoxDecoration(
                color: ThemeService.cardBg(context),
                border: Border(bottom: BorderSide(color: borderColor)),
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_rounded, size: 20),
                    style: IconButton.styleFrom(
                      backgroundColor: ThemeService.containerColor(context),
                      foregroundColor: textColor,
                      fixedSize: const Size(40, 40),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Todas las notificaciones',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: textColor,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (unreadCount > 0)
                    IconButton(
                      tooltip: 'Marcar todas como leídas',
                      onPressed: _markAllRead,
                      icon: Icon(Icons.done_all_rounded, color: primary),
                    ),
                ],
              ),
            ),
            Expanded(
              child: _isLoading
                  ? Center(child: CircularProgressIndicator(color: primary))
                  : _entries.isEmpty
                      ? _buildEmptyState(textColor, mutedColor, primary)
                      : RefreshIndicator(
                          color: primary,
                          onRefresh: _loadEntries,
                          child: ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                            itemCount: _entries.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 10),
                            itemBuilder: (context, index) =>
                                _buildEntryCard(_entries[index]),
                          ),
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(
      Color textColor, Color mutedColor, Color primary) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: ThemeService.containerColor(context),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.notifications_none_rounded,
                  color: primary, size: 30),
            ),
            const SizedBox(height: 14),
            Text(
              'Aún no tienes notificaciones',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: textColor,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Aquí aparecerán los avisos y recordatorios de asistencia y eventos.',
              textAlign: TextAlign.center,
              style: TextStyle(color: mutedColor, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEntryCard(Map<String, dynamic> entry) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final read = entry['read'] == true;
    final scheduled = entry['scheduled'] == true;
    final cancelled = entry['cancelled'] == true;
    final date = DateTime.tryParse('${entry['date']}') ?? DateTime.now();
    final textColor = isDark ? Colors.white : const Color(0xFF111827);
    final mutedColor =
        isDark ? const Color(0xFFB3C0C8) : const Color(0xFF64748B);
    final primary = ThemeService.primaryColor(context);
    final borderColor = ThemeService.cardBorder(context);
    final status = cancelled
        ? 'Cancelada'
        : scheduled && date.isAfter(DateTime.now())
            ? 'Programada'
            : scheduled
                ? 'Recordatorio enviado'
                : 'Aviso';

    return Material(
      color: ThemeService.cardBg(context),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _markRead(entry),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: borderColor),
            color: read ? null : primary.withValues(alpha: isDark ? 0.09 : 0.05),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: ThemeService.containerColor(context),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  scheduled
                      ? Icons.alarm_on_rounded
                      : Icons.notifications_active_outlined,
                  color: primary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            '${entry['title'] ?? 'Notificación'}',
                            style: TextStyle(
                              color: textColor,
                              fontSize: 14,
                              fontWeight: read
                                  ? FontWeight.w600
                                  : FontWeight.w700,
                            ),
                          ),
                        ),
                        if (!read)
                          Container(
                            width: 8,
                            height: 8,
                            margin: const EdgeInsets.only(left: 8, top: 5),
                            decoration: BoxDecoration(
                              color: primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${entry['body'] ?? ''}',
                      style: TextStyle(
                        color: mutedColor,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          _formatDate(date),
                          style: TextStyle(color: mutedColor, fontSize: 11),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(
                            color: cancelled
                                ? const Color(0xFFEF4444).withValues(alpha: .12)
                                : primary.withValues(alpha: .12),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            status,
                            style: TextStyle(
                              color: cancelled
                                  ? const Color(0xFFEF4444)
                                  : primary,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
