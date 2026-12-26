// Platform bridge for picking a chat file and opening/downloading
// a received one, without a file_picker/share plugin dependency
// (the PC build machine cannot reliably download new pub packages;
// see docs/SECURITY_NOTES.md). Android uses a small MethodChannel
// in MainActivity (ACTION_OPEN_DOCUMENT + cache file + FileProvider
// view/share intent); web uses a file input + Blob download.
// Other platforms report unsupported and the UI explains.
export 'chat_file_bridge_stub.dart'
    if (dart.library.js_interop) 'chat_file_bridge_web.dart';
