import 'package:web/web.dart' as web;

String _key(String uid) => 'meas_admin_notif_state_$uid';

// localStorage can throw (blocked by browser settings, quota). A failure reads
// as "nothing marked", which only means old notifications may show as unread.

String? readAdminNotificationState(String uid) {
  try {
    return web.window.localStorage.getItem(_key(uid));
  } catch (_) {
    return null;
  }
}

void writeAdminNotificationState(String uid, String json) {
  try {
    web.window.localStorage.setItem(_key(uid), json);
  } catch (_) {}
}
