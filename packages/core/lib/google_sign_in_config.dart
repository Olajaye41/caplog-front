import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:google_sign_in/google_sign_in.dart';

String? _nonEmptyEnv(String key) {
  final value = dotenv.env[key]?.trim();
  return value == null || value.isEmpty ? null : value;
}

GoogleSignIn createGoogleSignIn() {
  final googleClientId = _nonEmptyEnv('GOOGLE_CLIENT_ID');

  return GoogleSignIn(
    clientId: kIsWeb ? googleClientId : null,
    serverClientId:
        defaultTargetPlatform == TargetPlatform.android ? googleClientId : null,
  );
}
