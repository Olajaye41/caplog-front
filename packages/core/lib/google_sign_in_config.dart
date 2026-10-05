import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'config.dart';

GoogleSignIn createGoogleSignIn() {
  final googleClientId = CoreConfig.googleClientId.trim().isEmpty
      ? null
      : CoreConfig.googleClientId.trim();

  return GoogleSignIn(
    clientId: kIsWeb ? googleClientId : null,
    serverClientId:
        defaultTargetPlatform == TargetPlatform.android ? googleClientId : null,
  );
}
