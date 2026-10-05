import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import 'config.dart';
import 'google_sign_in_config.dart';

class SocialAuthCredential {
  const SocialAuthCredential({
    required this.provider,
    required this.token,
    this.email,
    this.name,
  });

  final String provider;
  final String token;
  final String? email;
  final String? name;
}

class SocialAuthService {
  SocialAuthService({GoogleSignIn? googleSignIn})
      : _googleSignIn = googleSignIn ?? createGoogleSignIn();

  final GoogleSignIn _googleSignIn;

  static bool get isAppleAvailableOnCurrentPlatform {
    if (kIsWeb) {
      return _appleWebAuthenticationOptions != null;
    }

    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS || TargetPlatform.macOS => true,
      _ => false,
    };
  }

  static WebAuthenticationOptions? get _appleWebAuthenticationOptions {
    final clientId = CoreConfig.appleServiceId.trim();
    final redirectUri = Uri.tryParse(CoreConfig.appleRedirectUri.trim());

    if (clientId.isEmpty || redirectUri == null) {
      return null;
    }

    return WebAuthenticationOptions(
      clientId: clientId,
      redirectUri: redirectUri,
    );
  }

  Future<SocialAuthCredential?> signIn(String provider) async {
    switch (provider) {
      case 'google':
        return _signInWithGoogle();
      case 'apple':
        return _signInWithApple();
      default:
        throw UnsupportedError('Unsupported social provider: $provider');
    }
  }

  Future<SocialAuthCredential?> _signInWithGoogle() async {
    await _googleSignIn.signOut();

    final googleUser = await _googleSignIn.signIn();
    if (googleUser == null) {
      return null;
    }

    final googleAuth = await googleUser.authentication;
    final idToken = googleAuth.idToken;

    if (idToken == null || idToken.isEmpty) {
      throw StateError('Failed to get ID token from Google');
    }

    return SocialAuthCredential(
      provider: 'google',
      token: idToken,
      email: googleUser.email,
      name: googleUser.displayName,
    );
  }

  Future<SocialAuthCredential?> _signInWithApple() async {
    try {
      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: const [
          AppleIDAuthorizationScopes.email,
          AppleIDAuthorizationScopes.fullName,
        ],
        webAuthenticationOptions: _appleWebAuthenticationOptions,
      );

      final identityToken = credential.identityToken;
      if (identityToken == null || identityToken.isEmpty) {
        throw StateError('Failed to get identity token from Apple');
      }

      final nameParts = [
        credential.givenName?.trim(),
        credential.familyName?.trim(),
      ].whereType<String>().where((value) => value.isNotEmpty).toList();

      return SocialAuthCredential(
        provider: 'apple',
        token: identityToken,
        email: credential.email,
        name: nameParts.isEmpty ? null : nameParts.join(' '),
      );
    } on SignInWithAppleAuthorizationException catch (error) {
      if (error.code == AuthorizationErrorCode.canceled) {
        return null;
      }
      rethrow;
    }
  }
}
