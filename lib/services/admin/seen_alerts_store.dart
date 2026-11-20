// Remembers, per Super Admin and per browser, when the bell's profile-update
// list was last looked at, so the badge does not come back after a reload.
//
// On Flutter Web (`dart.library.js_interop`) it lives in localStorage;
// everywhere else it falls back to memory. It holds a timestamp only, no
// personal data and no credential.
export 'seen_alerts_store_stub.dart'
    if (dart.library.js_interop) 'seen_alerts_store_web.dart';
