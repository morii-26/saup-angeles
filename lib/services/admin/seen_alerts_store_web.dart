import 'package:web/web.dart' as web;

String _key(String uid) => 'meas_profile_edits_seen_$uid';

// localStorage can throw (blocked by browser settings, quota). Any failure
// reads as "never looked", which only means the badge may show once more.

int? readProfileEditsSeenAt(String uid) {
  try {
    return int.tryParse(web.window.localStorage.getItem(_key(uid)) ?? '');
  } catch (_) {
    return null;
  }
}

void writeProfileEditsSeenAt(String uid, int epochMs) {
  try {
    web.window.localStorage.setItem(_key(uid), '$epochMs');
  } catch (_) {}
}
