import 'dart:typed_data';

/// Small chat-file attachments (Package C).
///
/// Firebase Storage needs the Blaze plan, so — exactly like chat
/// photos — file bytes live base64-encoded in their own Firestore
/// document `chatFiles/{messageId}` and the message doc carries only
/// metadata. The 700 KB cap keeps the base64 payload (~933 KB of
/// text) safely under Firestore's 1 MiB document limit. Rules mirror
/// these caps and the type allowlist, so a direct API caller cannot
/// store anything larger or of a different type.
///
/// Executables, scripts and active web content (html/svg/js) are
/// deliberately not allowed: a downloaded attachment must never be
/// able to run code or script in the recipient's browser/app.
const int kChatFileMaxBytes = 700000;
const int kChatFileMaxNameLength = 120;

/// Allowed extension -> MIME type. The MIME stored on the message
/// and file doc is always derived from this table (never trusted
/// from the picker), and rules check both against the same lists.
const Map<String, String> kChatFileTypes = {
  'pdf': 'application/pdf',
  'txt': 'text/plain',
  'md': 'text/markdown',
  'csv': 'text/csv',
  'rtf': 'application/rtf',
  'doc': 'application/msword',
  'docx':
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xls': 'application/vnd.ms-excel',
  'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'ppt': 'application/vnd.ms-powerpoint',
  'pptx':
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  'odt': 'application/vnd.oasis.opendocument.text',
  'ods': 'application/vnd.oasis.opendocument.spreadsheet',
  'odp': 'application/vnd.oasis.opendocument.presentation',
  'zip': 'application/zip',
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'webp': 'image/webp',
  'mp3': 'audio/mpeg',
  'm4a': 'audio/mp4',
  'ogg': 'audio/ogg',
  'wav': 'audio/wav',
};

/// `accept` attribute / intent type list for pickers.
String get chatFileAcceptList =>
    kChatFileTypes.keys.map((e) => '.$e').join(',');

String chatFileExtension(String name) {
  final dot = name.lastIndexOf('.');
  if (dot <= 0 || dot == name.length - 1) return '';
  return name.substring(dot + 1).toLowerCase();
}

String? chatFileMimeForName(String name) =>
    kChatFileTypes[chatFileExtension(name)];

/// Strips path separators, control characters and leading dots and
/// caps the length, preserving the extension so the type survives
/// truncation. Returns '' when nothing usable remains.
String sanitizeChatFileName(String raw) {
  var name = raw.split(RegExp(r'[/\\]')).last.trim();
  name = name.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), '');
  while (name.startsWith('.')) {
    name = name.substring(1);
  }
  // Lowercase the extension: rules match it case-sensitively.
  final ext0 = chatFileExtension(name);
  if (ext0.isNotEmpty) {
    name = '${name.substring(0, name.length - ext0.length)}$ext0';
  }
  if (name.length > kChatFileMaxNameLength) {
    final ext = chatFileExtension(name);
    final keep = kChatFileMaxNameLength - ext.length - 1;
    name = '${name.substring(0, keep)}.$ext';
  }
  return name;
}

enum ChatFileProblem { empty, tooLarge, typeNotAllowed, badName }

/// Validates a picked file before sending. Null = acceptable.
ChatFileProblem? validateChatFile(String name, int sizeBytes) {
  if (sizeBytes <= 0) return ChatFileProblem.empty;
  if (sizeBytes > kChatFileMaxBytes) return ChatFileProblem.tooLarge;
  if (sanitizeChatFileName(name).isEmpty) return ChatFileProblem.badName;
  if (chatFileMimeForName(name) == null) {
    return ChatFileProblem.typeNotAllowed;
  }
  return null;
}

/// A file the user picked, ready to send.
class PickedChatFile {
  final String name; // sanitized
  final String mime;
  final Uint8List bytes;
  const PickedChatFile(
      {required this.name, required this.mime, required this.bytes});
  int get size => bytes.length;
}

/// File bytes + metadata fetched for opening/downloading.
class ChatFileData {
  final String name;
  final String mime;
  final Uint8List bytes;
  const ChatFileData(
      {required this.name, required this.mime, required this.bytes});
}

/// "812 B" / "12.4 KB" / "0.7 MB" for the bubble.
String formatChatFileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
