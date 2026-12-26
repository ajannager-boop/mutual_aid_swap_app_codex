// Opening external links (landing / store) without a url_launcher
// dependency: on web a new browser tab, elsewhere the caller falls
// back to copying the link (native builds are already the app).
export 'open_external_stub.dart'
    if (dart.library.js_interop) 'open_external_web.dart';
