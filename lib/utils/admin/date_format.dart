import '/services/clock/app_clock.dart';
String formatDate(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

String formatDateTime(DateTime? d) {
  if (d == null) return '-';

  return '${formatDate(d)} '
      '${d.hour.toString().padLeft(2, '0')}:'
      '${d.minute.toString().padLeft(2, '0')}';
}

/// "just now", "12m ago", "3h ago", "2d ago".
String timeAgo(DateTime d) {
  final diff = AppClock.now().difference(d);

  if (diff.inMinutes < 1) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';

  return '${diff.inDays}d ago';
}
