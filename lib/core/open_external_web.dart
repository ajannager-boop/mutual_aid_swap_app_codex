import 'dart:js_interop';

@JS('window.open')
external JSObject? _open(String url, String target);

/// Opens [url] in a new tab. Returns false if the browser blocked
/// it, so the caller can fall back to copying the link.
bool openExternalUrl(String url) {
  try {
    return _open(url, '_blank') != null;
  } catch (_) {
    return false;
  }
}
