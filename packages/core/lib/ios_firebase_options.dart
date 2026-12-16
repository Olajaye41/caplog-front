import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

FirebaseOptions? iosFirebaseOptions(String bundleId) {
  final env = dotenv.env;
  final appId = env['FIREBASE_IOS_APP_ID']?.trim() ?? '';
  final apiKey = env['FIREBASE_IOS_API_KEY']?.trim() ?? '';
  final sender = env['FIREBASE_MESSAGING_SENDER_ID']?.trim() ?? '';
  final project = env['FIREBASE_PROJECT_ID']?.trim() ?? '';

  // FirebaseCore can abort the process if given a web app ID on iOS.
  final match = RegExp(r'^1:([0-9]+):ios:[0-9a-fA-F]+$').firstMatch(appId);
  if (env['FIREBASE_IOS_BUNDLE_ID']?.trim() != bundleId ||
      match == null ||
      match.group(1) != sender ||
      apiKey.isEmpty ||
      project.isEmpty) {
    return null;
  }

  return FirebaseOptions(
    apiKey: apiKey,
    appId: appId,
    messagingSenderId: sender,
    projectId: project,
    storageBucket: env['FIREBASE_STORAGE_BUCKET'],
    iosBundleId: bundleId,
  );
}
