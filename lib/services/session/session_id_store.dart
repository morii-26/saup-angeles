// Remembers this browser's session ID across page reloads.
//
// On Flutter Web (`dart.library.js_interop`) it lives in localStorage, the
// same lifetime as Firebase Auth's own saved sign-in, so a reload keeps both.
// Everywhere else it falls back to memory.
//
// The ID is not a credential (Firebase Auth is): it only says "this browser
// is the session that last signed in", so it needs no secure storage.
export 'session_id_store_stub.dart'
    if (dart.library.js_interop) 'session_id_store_web.dart';
