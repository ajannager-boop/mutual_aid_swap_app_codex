import 'dart:js_interop';

/// Web PWA install helpers. index.html captures
/// `beforeinstallprompt` into `window.__deferredInstallPrompt`
/// before Flutter boots, so the event is not lost.

@JS('window')
external _Window get _window;

extension type _Window(JSObject _) implements JSObject {
  external _Navigator get navigator;
  external JSObject? get __deferredInstallPrompt;
  external set __deferredInstallPrompt(JSObject? value);
  external _MediaQueryList matchMedia(String query);
}

extension type _Navigator(JSObject _) implements JSObject {
  external String get userAgent;
  external bool? get standalone;
}

extension type _MediaQueryList(JSObject _) implements JSObject {
  external bool get matches;
}

extension type _InstallPromptEvent(JSObject _) implements JSObject {
  external JSPromise<JSAny?> prompt();
}

String get _ua {
  try {
    return _window.navigator.userAgent;
  } catch (_) {
    return '';
  }
}

/// iPhone/iPad Safari (not Chrome/Firefox on iOS, which cannot
/// install PWAs either but also cannot show the Share-sheet flow
/// the instructions describe; they still get the sheet via
/// Settings, just not the automatic hint).
bool get isIosSafari {
  final ua = _ua;
  final ios = ua.contains('iPhone') || ua.contains('iPad');
  return ios &&
      ua.contains('Safari') &&
      !ua.contains('CriOS') &&
      !ua.contains('FxiOS');
}

/// Already running as an installed PWA.
bool get isStandalonePwa {
  try {
    if (_window.navigator.standalone == true) return true;
    return _window.matchMedia('(display-mode: standalone)').matches;
  } catch (_) {
    return false;
  }
}

/// Android Chrome offered an install prompt we can replay.
bool get canPromptInstall {
  try {
    return _window.__deferredInstallPrompt != null;
  } catch (_) {
    return false;
  }
}

/// Replays the captured install prompt. Returns false when no
/// prompt is available (caller shows manual instructions).
Future<bool> promptInstall() async {
  try {
    final event = _window.__deferredInstallPrompt;
    if (event == null) return false;
    _window.__deferredInstallPrompt = null;
    await (_InstallPromptEvent(event).prompt()).toDart;
    return true;
  } catch (_) {
    return false;
  }
}
