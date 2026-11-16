// Platform switch for saving PDF bytes to the user's machine.
//
// On Flutter Web (`dart.library.js_interop`) the bytes are handed to the
// browser as a Blob download. Everywhere else it falls back to the `printing`
// package's share sheet.
export 'pdf_download_stub.dart'
    if (dart.library.js_interop) 'pdf_download_web.dart';