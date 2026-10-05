import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AuthRepository {
  AuthRepository._();
  static final AuthRepository instance = AuthRepository._();

  SharedPreferences? _prefs;
  FlutterSecureStorage? _secureStorage;
  String? _token;
  Map<String, dynamic>? _user;
  VoidCallback? _onUnauthorized;

  String? get token => _token;
  Map<String, dynamic>? get user => _user;

  Future<void> init({FlutterSecureStorage? secureStorage}) async {
    _prefs = await SharedPreferences.getInstance();
    _secureStorage = secureStorage ?? _secureStorage ?? const FlutterSecureStorage();
    _token = await _secureStorage?.read(key: 'auth_token');
    if (_token == null) {
      final legacyToken = _prefs?.getString('auth_token');
      if (legacyToken != null) {
        _token = legacyToken;
        await _secureStorage?.write(key: 'auth_token', value: legacyToken);
        await _prefs?.remove('auth_token');
      }
    }
    String? raw = await _secureStorage?.read(key: 'auth_user');
    if (raw == null) {
      final legacyUser = _prefs?.getString('auth_user');
      if (legacyUser != null) {
        raw = legacyUser;
        await _secureStorage?.write(key: 'auth_user', value: legacyUser);
        await _prefs?.remove('auth_user');
      }
    }
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          _user = decoded;
        } else if (decoded is Map) {
          _user = decoded.map(
            (key, value) => MapEntry(key.toString(), value),
          );
        }
      } catch (_) {
        _user = null;
      }
    }
  }

  void setOnUnauthorized(VoidCallback callback) {
    _onUnauthorized = callback;
  }

  VoidCallback? get onUnauthorized => _onUnauthorized;

  Future<void> saveAuth(String token, Map<String, dynamic>? user) async {
    _token = token;
    _user = user;
    _secureStorage ??= const FlutterSecureStorage();
    await _secureStorage?.write(key: 'auth_token', value: token);
    await _prefs?.remove('auth_token');
    if (user != null) {
      await _secureStorage?.write(key: 'auth_user', value: jsonEncode(user));
    } else {
      await _secureStorage?.delete(key: 'auth_user');
    }
    await _prefs?.remove('auth_user');
  }

  Future<void> saveUser(Map<String, dynamic>? user) async {
    _user = user;
    _secureStorage ??= const FlutterSecureStorage();
    if (user == null) {
      await _secureStorage?.delete(key: 'auth_user');
    } else {
      await _secureStorage?.write(key: 'auth_user', value: jsonEncode(user));
    }
    await _prefs?.remove('auth_user');
  }

  Future<void> clear() async {
    _token = null;
    _user = null;
    _secureStorage ??= const FlutterSecureStorage();
    await _secureStorage?.delete(key: 'auth_token');
    await _secureStorage?.delete(key: 'auth_user');
    await _prefs?.remove('auth_token');
    await _prefs?.remove('auth_user');
  }
}
