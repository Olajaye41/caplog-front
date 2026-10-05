import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'api_client.dart';
import 'auth_repository.dart';
import 'utils/fcm_utils.dart';

class AuthStore extends ChangeNotifier {
  AuthStore(this._repo, {http.Client? client}) : _client = client {
    _token = _repo.token;
    _user = _repo.user;
  }

  final AuthRepository _repo;
  final http.Client? _client;
  String? _token;
  Map<String, dynamic>? _user;

  String? get token => _token;
  Map<String, dynamic>? get user => _user;
  bool get isLoggedIn => _token != null;

  Future<Map<String, dynamic>> login({
    required String identifier,
    required String password,
    required String baseUrl,
    bool usePhone = false,
    String? role,
  }) async {
    final payload = <String, dynamic>{
      'password': password,
      if (usePhone) 'phone': identifier else 'email': identifier,
      if (role != null) 'role': role,
    };
    final api = ApiClient(baseUrl: baseUrl);
    final response = await api.post('/auth/login', payload);

    final tokenValue = response['token'];
    if (tokenValue is! String || tokenValue.isEmpty) {
      throw Exception('Invalid login response: missing token');
    }

    final rawUser = response['user'];
    final userData = _normalizeUserData(rawUser);

    _token = tokenValue;
    _user = userData;
    await _repo.saveAuth(tokenValue, userData);
    notifyListeners();

    return {
      'token': tokenValue,
      if (userData != null) 'user': userData,
    };
  }

  Future<Map<String, dynamic>> register({
    required String name,
    required String email,
    required String phone,
    required String password,
    required String baseUrl,
    String role = 'passenger',
  }) async {
    final api = ApiClient(baseUrl: baseUrl);
    final response = await api.post('/auth/register', {
      'name': name,
      'email': email,
      'phone': phone,
      'password': password,
      'role': role,
    });

    final tokenValue = response['token'];
    if (tokenValue is! String || tokenValue.isEmpty) {
      throw Exception('Invalid registration response: missing token');
    }

    final rawUser = response['user'];
    final userData = _normalizeUserData(rawUser);

    _token = tokenValue;
    _user = userData;
    await _repo.saveAuth(tokenValue, userData);
    notifyListeners();

    return {
      'token': tokenValue,
      if (userData != null) 'user': userData,
    };
  }

  Future<void> loginWithToken(String token, Map<String, dynamic> user) async {
    final normalized = _normalizeUserData(user) ?? user;
    _token = token;
    _user = normalized;
    await _repo.saveAuth(token, normalized);
    notifyListeners();
  }

  Future<void> logout() async {
    try {
      await FcmUtils.deleteToken();
    } catch (_) {}
    _token = null;
    _user = null;
    await _repo.clear();
    notifyListeners();
  }

  Future<void> refreshProfile({required String baseUrl}) async {
    if (_token == null) return;
    final api = ApiClient(baseUrl: baseUrl, authToken: _token, client: _client);
    final res = await api.get('/me');
    final normalized = _normalizeUserData(res);
    if (normalized != null) {
      _user = normalized;
      await _repo.saveUser(normalized);
      notifyListeners();
    }
  }

  Map<String, dynamic>? _normalizeUserData(Object? raw) {
    if (raw == null) {
      return null;
    }
    if (raw is Map<String, dynamic>) {
      return Map<String, dynamic>.from(raw);
    }
    if (raw is Map) {
      return Map<String, dynamic>.fromEntries(
        raw.entries.map((entry) => MapEntry(entry.key.toString(), entry.value)),
      );
    }
    return null;
  }
}
