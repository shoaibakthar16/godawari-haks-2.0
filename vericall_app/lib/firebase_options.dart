import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Generated Firebase configuration for project: vericall-ai-guard.
/// Wire with `firebase_core` once added to pubspec.yaml:
///   await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
class DefaultFirebaseOptions {
  static const Map<String, String> web = {
    'apiKey': 'AIzaSyBXWFLy-hTpLOkC9iNweuWdCbdxRmATCYc',
    'appId': '1:303274945384:web:3c07bcdb44a7373fa784dd',
    'messagingSenderId': '303274945384',
    'projectId': 'vericall-ai-guard',
    'authDomain': 'vericall-ai-guard.firebaseapp.com',
    'storageBucket': 'vericall-ai-guard.firebasestorage.app',
  };

  static Map<String, String> get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.windows:
        return web;
      default:
        return web;
    }
  }
}
