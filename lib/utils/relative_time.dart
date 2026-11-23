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

/// "Updated just now", "Updated 1 minute ago", "Updated 3 hours ago",
/// "Updated 2 days ago", "Updated 1 month ago", "Updated 2 years ago".
///
/// Whole units, rounded down, with singular/plural handled. A time slightly
/// in the future (a device clock a little ahead) reads as "just now" instead
/// of a negative number. [now] is a parameter for the same reason as in
/// [relativeTimeLabel].
String updatedAgoLabel(DateTime time, DateTime now) {
  final diff = now.difference(time);

  String unit(int n, String word) => '$n $word${n == 1 ? '' : 's'}';

  if (diff.inSeconds < 60) return 'Updated just now';
  if (diff.inMinutes < 60) return 'Updated ${unit(diff.inMinutes, 'minute')} ago';
  if (diff.inHours < 24) return 'Updated ${unit(diff.inHours, 'hour')} ago';
  if (diff.inDays < 30) return 'Updated ${unit(diff.inDays, 'day')} ago';
  if (diff.inDays < 365) {
    return 'Updated ${unit(diff.inDays ~/ 30, 'month')} ago';
  }

  return 'Updated ${unit(diff.inDays ~/ 365, 'year')} ago';
}

/// "just now", "1 minute ago", "3 hours ago", "2 days ago", "1 month ago",
/// "2 years ago": [updatedAgoLabel] without the "Updated" prefix, for fields
/// that are not updates (a warning issued, a counter reset). A time slightly
/// in the future reads as "just now" instead of a negative number.
String agoLabel(DateTime time, DateTime now) {
  final diff = now.difference(time);

  String unit(int n, String word) => '$n $word${n == 1 ? '' : 's'}';

  if (diff.inSeconds < 60) return 'just now';
  if (diff.inMinutes < 60) return '${unit(diff.inMinutes, 'minute')} ago';
  if (diff.inHours < 24) return '${unit(diff.inHours, 'hour')} ago';
  if (diff.inDays < 30) return '${unit(diff.inDays, 'day')} ago';
  if (diff.inDays < 365) return '${unit(diff.inDays ~/ 30, 'month')} ago';

  return '${unit(diff.inDays ~/ 365, 'year')} ago';
}
