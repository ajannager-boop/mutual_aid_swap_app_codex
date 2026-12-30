import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Firebase client options for the isolated Elver test project.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        return web;
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyBHUU8ioaC2IM3avpgypPSDA2akT2i2BXI',
    appId: '1:290762027240:android:8456ab23122da311e2995d',
    messagingSenderId: '290762027240',
    projectId: 'elver-codex',
    storageBucket: 'elver-codex.firebasestorage.app',
  );

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyD77Em7WoxgxJToWZTZWzdhkBtl5fyoUlg',
    authDomain: 'elver-codex.firebaseapp.com',
    projectId: 'elver-codex',
    storageBucket: 'elver-codex.firebasestorage.app',
    messagingSenderId: '290762027240',
    appId: '1:290762027240:web:037ca9d24e82995ae2995d',
  );
}
