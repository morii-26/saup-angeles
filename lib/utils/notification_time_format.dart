/// Formats a notification timestamp as e.g. "Oct 3, 2026 • 2:41 PM",
/// in the viewer's local time.
String formatNotificationTimestamp(DateTime time) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final t = time.toLocal();
  final hour12 = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final minute = t.minute.toString().padLeft(2, '0');
  final period = t.hour < 12 ? 'AM' : 'PM';
  return '${months[t.month - 1]} ${t.day}, ${t.year} • $hour12:$minute $period';
}