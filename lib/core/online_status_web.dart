import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Web connectivity from navigator.onLine.
Future<bool> isOnline() async {
  try {
    final nav = globalContext.getProperty('navigator'.toJS);
    if (nav is JSObject) {
      final onLine = nav.getProperty('onLine'.toJS);
      if (onLine is JSBoolean) return onLine.toDart;
    }
  } catch (_) {}
  return true;
}
