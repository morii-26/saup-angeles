// Remembers, per Super Admin and per browser, which bell notifications were
// read and which were cleared. admin_notifications is write-protected by
// firestore.rules (only Cloud Functions write it), so this state cannot live
// in Firestore; it lives with the browser instead.
//
// On Flutter Web (`dart.library.js_interop`) it is kept in localStorage;
// everywhere else it falls back to memory. It stores notification IDs only:
// no personal data and no credential.
export 'admin_notification_state_store_stub.dart'
    if (dart.library.js_interop) 'admin_notification_state_store_web.dart';
