import 'package:web/web.dart' as web;

// One key per account, so two accounts used in turn never read each other's.
String _key(String uid) => 'meas_session_$uid';

// localStorage can throw (blocked by browser settings, quota). Treat any
// failure as "nothing stored": the app then asks the person to sign in again
// instead of guessing.

String? readStoredSessionId(String uid) {
  try {
    return web.window.localStorage.getItem(_key(uid));
  } catch (_) {
    return null;
  }
}

void writeStoredSessionId(String uid, String sessionId) {
  try {
    web.window.localStorage.setItem(_key(uid), sessionId);
  } catch (_) {}
}

void clearStoredSessionId(String uid) {
  try {
    web.window.localStorage.removeItem(_key(uid));
  } catch (_) {}
}
