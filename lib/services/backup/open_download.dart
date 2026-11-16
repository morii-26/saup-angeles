// Platform switch for starting a browser download from a URL.
export 'open_download_stub.dart'
    if (dart.library.js_interop) 'open_download_web.dart';
