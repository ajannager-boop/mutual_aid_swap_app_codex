import 'package:flutter/services.dart';

import 'chat_file.dart';

const _channel = MethodChannel('paylas/chat_files');

/// Android: system document picker. Returns null when the user
/// cancels. Throws [ChatFileProblem] for oversize/disallowed files
/// and [PlatformException]/[MissingPluginException] when the
/// platform has no picker (iOS/desktop for now).
Future<PickedChatFile?> pickChatFile() async {
  final result = await _channel.invokeMapMethod<String, dynamic>('pickFile', {
    'maxBytes': kChatFileMaxBytes,
    'extensions': kChatFileTypes.keys.toList(),
  });
  if (result == null) return null;
  final name = sanitizeChatFileName((result['name'] ?? '').toString());
  final bytes = result['bytes'] as Uint8List? ?? Uint8List(0);
  final problem = validateChatFile(name, bytes.length);
  if (problem != null) throw problem;
  return PickedChatFile(
      name: name, mime: chatFileMimeForName(name)!, bytes: bytes);
}

/// Android: writes the file to the app cache and opens it with the
/// user's viewer app; when no viewer exists it falls back to the
/// share sheet so the file can still be saved elsewhere. Returns
/// 'opened' or 'shared'.
Future<String> openChatFile(ChatFileData file) async {
  final result = await _channel.invokeMethod<String>('openFile', {
    'name': sanitizeChatFileName(file.name),
    'mime': file.mime,
    'bytes': file.bytes,
  });
  return result ?? 'opened';
}
