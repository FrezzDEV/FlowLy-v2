import 'package:firebase_core/firebase_core.dart';

/// Firebase values are injected by CI/local build flags, never committed.
class DefaultFirebaseOptions {
  static const apiKey = String.fromEnvironment('FLOWLY_FIREBASE_API_KEY');
  static const appId = String.fromEnvironment('FLOWLY_FIREBASE_APP_ID');
  static const messagingSenderId =
      String.fromEnvironment('FLOWLY_FIREBASE_MESSAGING_SENDER_ID');
  static const projectId = String.fromEnvironment('FLOWLY_FIREBASE_PROJECT_ID');

  static FirebaseOptions? get currentPlatform {
    if (apiKey.isEmpty ||
        appId.isEmpty ||
        messagingSenderId.isEmpty ||
        projectId.isEmpty) {
      return null;
    }
    return const FirebaseOptions(
      apiKey: apiKey,
      appId: appId,
      messagingSenderId: messagingSenderId,
      projectId: projectId,
    );
  }
}
