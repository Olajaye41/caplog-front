import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AuthRepository {
  AuthRepository._();
  static final AuthRepository instance = AuthRepository._();

  SharedPreferences? _prefs;
  String? _token;
  Map<String, dynamic>? _user;
  VoidCallback? _onUnauthorized;

  String? get token => _token;
  Map<String, dynamic>? get user => _user;

  Future<void> init() async {
    _prefs ??= await SharedPreferences.getInstance();
    _token = _prefs?.getString('auth_token');
    final raw = _prefs?.getString('auth_user');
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
    await _prefs?.setString('auth_token', token);
    if (user != null) {
      await _prefs?.setString('auth_user', jsonEncode(user));
    }
  }

  Future<void> saveUser(Map<String, dynamic>? user) async {
    _user = user;
    if (user == null) {
      await _prefs?.remove('auth_user');
    } else {
      await _prefs?.setString('auth_user', jsonEncode(user));
    }
  }

  Future<void> clear() async {
    _token = null;
    _user = null;
    await _prefs?.remove('auth_token');
    await _prefs?.remove('auth_user');
  }
}
