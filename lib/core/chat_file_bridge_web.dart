import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'chat_file.dart';

/// Web: hidden `<input type=file>` picker. Returns null when the
/// user cancels (no change event within the focus-return grace
/// period). Throws [ChatFileProblem] for oversize/disallowed files;
/// size is checked from File.size before reading any bytes.
Future<PickedChatFile?> pickChatFile() async {
  final input = _document.createElement('input') as _Input;
  input.type = 'file';
  input.accept = chatFileAcceptList;
  input.style.display = 'none';
  _document.body.appendChild(input as JSObject);
  final completer = Completer<PickedChatFile?>();
  var settled = false;
  void settle(PickedChatFile? value, [Object? error]) {
    if (settled) return;
    settled = true;
    input.remove();
    if (error != null) {
      completer.completeError(error);
    } else {
      completer.complete(value);
    }
  }

  input.onchange = (() {
    () async {
      try {
        final files = input.files;
        if (files == null || files.length == 0) {
          settle(null);
          return;
        }
        final file = files.item(0)!;
        final name = sanitizeChatFileName(file.name);
        final problem = validateChatFile(name, file.size);
        if (problem != null) {
          settle(null, problem);
          return;
        }
        final buffer = await file.arrayBuffer().toDart;
        final bytes = Uint8List.view(buffer.toDart);
        final recheck = validateChatFile(name, bytes.length);
        if (recheck != null) {
          settle(null, recheck);
          return;
        }
        settle(PickedChatFile(
            name: name, mime: chatFileMimeForName(name)!, bytes: bytes));
      } catch (e) {
        settle(null, e);
      }
    }();
  }).toJS;
  // Cancel detection: the window regains focus without a change
  // event. Give the change handler a grace period first.
  _window.addEventListener(
    'focus',
    (() {
      Future<void>.delayed(const Duration(milliseconds: 600), () {
        if (!settled && (input.files == null || input.files!.length == 0)) {
          settle(null);
        }
      });
    }).toJS,
    {'once': true}.jsify(),
  );
  input.click();
  return completer.future;
}

/// Web: Blob download with the original filename. The MIME comes
/// from our allowlist table, never from the sender, and active
/// content types are not in the table at all.
Future<String> openChatFile(ChatFileData file) async {
  final blob = _Blob([file.bytes.toJS].toJS, _BlobOptions(type: file.mime));
  final url = _URL.createObjectURL(blob);
  final anchor = _document.createElement('a') as _Anchor;
  anchor.href = url;
  anchor.download = sanitizeChatFileName(file.name);
  anchor.click();
  // Revoke after the browser has taken the download.
  Future<void>.delayed(
      const Duration(seconds: 5), () => _URL.revokeObjectURL(url));
  return 'downloaded';
}

@JS('document')
external _Document get _document;

@JS('window')
external _Window get _window;

extension type _Window(JSObject _) implements JSObject {
  external void addEventListener(
      String type, JSFunction listener, JSAny? options);
}

extension type _Document(JSObject _) implements JSObject {
  external JSObject createElement(String tag);
  external _Body get body;
}

extension type _Body(JSObject _) implements JSObject {
  external void appendChild(JSObject node);
}

extension type _Style(JSObject _) implements JSObject {
  external set display(String value);
}

extension type _Input(JSObject _) implements JSObject {
  external set type(String value);
  external set accept(String value);
  external _Style get style;
  external set onchange(JSFunction? handler);
  external _FileList? get files;
  external void click();
  external void remove();
}

extension type _FileList(JSObject _) implements JSObject {
  external int get length;
  external _File? item(int index);
}

extension type _File(JSObject _) implements JSObject {
  external String get name;
  external int get size;
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

extension type _Anchor(JSObject _) implements JSObject {
  external set href(String value);
  external set download(String value);
  external void click();
}

@JS('Blob')
extension type _Blob._(JSObject _) implements JSObject {
  external factory _Blob(JSArray<JSUint8Array> parts, _BlobOptions options);
}

extension type _BlobOptions._(JSObject _) implements JSObject {
  external factory _BlobOptions({String type});
}

@JS('URL')
extension type _URL(JSObject _) implements JSObject {
  external static String createObjectURL(JSObject blob);
  external static void revokeObjectURL(String url);
}
