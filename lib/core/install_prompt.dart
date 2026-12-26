// PWA install helpers: Android Chrome's beforeinstallprompt and
// iOS Safari detection for the Add-to-Home-Screen instructions.
// Non-web builds get inert stubs.
export 'install_prompt_stub.dart'
    if (dart.library.js_interop) 'install_prompt_web.dart';
