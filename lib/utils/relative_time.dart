/// "Just now", "7 min ago", "3 hr ago", "2 d ago".
///
/// [now] is a parameter (callers pass AppClock.now()) so the label follows
/// the app's own date and time, not the device's, and so it can be tested.
String relativeTimeLabel(DateTime time, DateTime now) {
  final diff = now.difference(time);

  if (diff.inSeconds < 60) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} hr ago';

  return '${diff.inDays} d ago';
}
