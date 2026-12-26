import 'dart:io';

/// Best-effort connectivity check before a model download, so the
/// UI can say "offline" instead of a generic failure. A DNS lookup
/// is enough: downloads need DNS anyway. Any error reads as offline.
Future<bool> isOnline() async {
  try {
    final result = await InternetAddress.lookup('example.com')
        .timeout(const Duration(seconds: 3));
    return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
  } catch (_) {
    return false;
  }
}
