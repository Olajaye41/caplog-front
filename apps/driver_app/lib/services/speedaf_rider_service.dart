import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'speedaf_aes.dart';

class SpeedafSession {
  final String username;
  final String dispatcherName;
  final String dispatcherCode;
  final String siteCode;
  final String siteName;
  final String accessToken;
  final DateTime? tokenExpiresAt;

  const SpeedafSession({
    required this.username,
    required this.dispatcherName,
    required this.dispatcherCode,
    required this.siteCode,
    required this.siteName,
    required this.accessToken,
    this.tokenExpiresAt,
  });

  bool get isValid =>
      accessToken.isNotEmpty &&
      (tokenExpiresAt == null || tokenExpiresAt!.isAfter(DateTime.now()));

  Map<String, dynamic> toJson() => {
        'username': username,
        'dispatcher_name': dispatcherName,
        'dispatcher_code': dispatcherCode,
        'site_code': siteCode,
        'site_name': siteName,
        'access_token': accessToken,
        'token_expires_at': tokenExpiresAt?.toIso8601String(),
      };

  factory SpeedafSession.fromJson(Map<String, dynamic> json) => SpeedafSession(
        username: json['username']?.toString() ?? '',
        dispatcherName: json['dispatcher_name']?.toString() ?? '',
        dispatcherCode: json['dispatcher_code']?.toString() ?? '',
        siteCode: json['site_code']?.toString() ?? '234495',
        siteName: json['site_name']?.toString() ?? 'CBQ-CBQ',
        accessToken: json['access_token']?.toString() ?? '',
        tokenExpiresAt: json['token_expires_at'] != null
            ? DateTime.tryParse(json['token_expires_at'].toString())
            : null,
      );
}

class SpeedafRiderService {
  SpeedafRiderService._();
  static final SpeedafRiderService instance = SpeedafRiderService._();

  static const String baseUrl = 'https://ope.speedaf.com';
  static const String _prefsKey = 'speedaf_driver_session_v1';

  SpeedafSession? _currentSession;
  SpeedafSession? get session => _currentSession;
  bool get isConnected => _currentSession?.isValid == true;

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefsKey);
      if (saved != null) {
        final data = jsonDecode(saved) as Map<String, dynamic>;
        _currentSession = SpeedafSession.fromJson(data);
      }
    } catch (e) {
      debugPrint('SpeedafRiderService.init error: $e');
    }
  }

  Future<void> saveSession(SpeedafSession session) async {
    _currentSession = session;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(session.toJson()));
    } catch (e) {
      debugPrint('SpeedafRiderService.saveSession error: $e');
    }
  }

  Future<void> clearSession() async {
    _currentSession = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefsKey);
    } catch (e) {
      debugPrint('SpeedafRiderService.clearSession error: $e');
    }
  }

  Future<SpeedafSession?> autoRefreshFromBackend(
      String backendToken, String apiBase) async {
    try {
      final uri = Uri.parse('$apiBase/driver/packages/speedaf/token');
      final res = await http.post(
        uri,
        headers: {
          'Authorization': 'Bearer $backendToken',
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'force_refresh': false}),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        if (data['status'] == 'success' && data['data'] is Map) {
          final d = data['data'] as Map<String, dynamic>;
          final token = d['access_token']?.toString() ?? '';
          if (token.isNotEmpty) {
            final siteCode = d['site_code']?.toString() ?? '234495';
            final dispatcherCode = d['dispatcher_code']?.toString() ?? '';
            final dispatcherName = d['dispatcher_name']?.toString() ?? '';
            final expiresAtStr = d['token_expires_at']?.toString();
            final expiresAt =
                expiresAtStr != null ? DateTime.tryParse(expiresAtStr) : null;

            final refreshed = SpeedafSession(
              username: dispatcherCode,
              dispatcherName: dispatcherName,
              dispatcherCode: dispatcherCode,
              siteCode: siteCode,
              siteName: siteCode == '234495' ? 'CBQ-CBQ' : siteCode,
              accessToken: token,
              tokenExpiresAt: expiresAt,
            );
            await saveSession(refreshed);
            return refreshed;
          }
        }
      }
    } catch (e) {
      debugPrint('SpeedafRiderService.autoRefreshFromBackend error: $e');
    }
    return null;
  }

  Map<String, String> _pdaHeaders(String token, String siteCode) {
    return {
      'Authorization': token,
      'User-Agent': 'okhttp/4.9.1',
      'Scan-Source': 'Android samsung SM-S908E b0q',
      'Timezone': 'GMT+01:00',
      'user_selects_country': 'NG',
      'user_selects_site': siteCode.isNotEmpty ? siteCode : '234495',
      'version': '1.0.151',
      'Content-Type': 'application/json; charset=UTF-8',
      'Default-Lang': '1',
      'Lang': 'en_US',
    };
  }

  Future<SpeedafSession> directLogin(String username, String password) async {
    final cleanUsername = username.trim();
    final cleanPassword = password.trim();
    final encryptedPassword = SpeedafAes.encrypt(cleanPassword);

    final loginUri = Uri.parse('$baseUrl/basic/token/login');
    final loginRes = await http.post(
      loginUri,
      headers: {
        'Content-Type': 'application/json; charset=UTF-8',
        'User-Agent': 'okhttp/4.9.1',
        'Scan-Source': 'Android samsung SM-S908E b0q',
        'version': '1.0.151',
        'Default-Lang': '1',
        'Lang': 'en_US',
      },
      body: jsonEncode({
        'userName': cleanUsername,
        'password': encryptedPassword,
      }),
    );

    final loginData = jsonDecode(loginRes.body) as Map<String, dynamic>;
    if (loginRes.statusCode != 200 || loginData['success'] != true) {
      final errorMsg =
          loginData['error']?['message']?.toString() ?? 'SpeedAF login failed.';
      throw Exception(errorMsg);
    }

    final token = loginData['data']?['access_token']?.toString();
    final expiresIn = loginData['data']?['expires_in'] as int? ?? 86400;
    if (token == null || token.isEmpty) {
      throw Exception('SpeedAF access token missing.');
    }

    // Fetch user details from SpeedAF
    String dispatcherName = cleanUsername;
    String dispatcherCode = cleanUsername;
    String siteCode = '234495';
    String siteName = 'CBQ-CBQ';

    try {
      final infoUri = Uri.parse('$baseUrl/basic/users/getInfo');
      final infoRes = await http.get(
        infoUri,
        headers: _pdaHeaders(token, siteCode),
      );
      if (infoRes.statusCode == 200) {
        final infoData = jsonDecode(infoRes.body) as Map<String, dynamic>;
        final userVo = infoData['data']?['userVo'] as Map<String, dynamic>?;
        if (userVo != null) {
          dispatcherName = userVo['name']?.toString() ?? dispatcherName;
          dispatcherCode = userVo['userName']?.toString() ?? dispatcherCode;
          siteCode = userVo['siteCode']?.toString() ?? siteCode;
          siteName = userVo['siteName']?.toString() ?? siteName;
        } else {
          debugPrint('SpeedAF getInfo: userVo was null, using defaults');
        }
      } else {
        debugPrint('SpeedAF getInfo HTTP ${infoRes.statusCode}: ${infoRes.body}');
      }
    } catch (e) {
      debugPrint('SpeedAF getInfo error: $e');
    }

    final newSession = SpeedafSession(
      username: cleanUsername,
      dispatcherName: dispatcherName,
      dispatcherCode: dispatcherCode,
      siteCode: siteCode,
      siteName: siteName,
      accessToken: token,
      tokenExpiresAt: DateTime.now().add(Duration(seconds: expiresIn - 300)),
    );

    await saveSession(newSession);
    return newSession;
  }

  /// Workflow 1: Dispatch Scanning (Check & Add)
  Future<Map<String, dynamic>> dispatchScan(String waybillCode) async {
    final sess = _currentSession;
    if (sess == null || !sess.isValid) {
      throw Exception('SpeedAF account not connected or session expired.');
    }

    final cleanCode = waybillCode.trim();
    final headers = _pdaHeaders(sess.accessToken, sess.siteCode);

    // 1. checkAndAdd
    final checkUri = Uri.parse('$baseUrl/manager/pda/dispatchScan/checkAndAdd');
    final checkRes = await http.post(
      checkUri,
      headers: headers,
      body: jsonEncode({
        'waybillCode': cleanCode,
        'dispatcherCode': sess.dispatcherCode,
        'dispatcherName': sess.dispatcherName,
        'blCreateArrival': '0',
      }),
    );

    final checkData = jsonDecode(checkRes.body) as Map<String, dynamic>;
    if (checkData['success'] != true) {
      final errorCode = checkData['error']?['code']?.toString();
      final errorMsg = checkData['error']?['message']?.toString() ??
          'SpeedAF check failed.';
      return {
        'success': false,
        'error_code': errorCode,
        'message': errorMsg,
        'data': null,
      };
    }

    // 2. add
    final addUri = Uri.parse('$baseUrl/manager/pda/dispatchScan/add');
    final addRes = await http.post(
      addUri,
      headers: headers,
      body: jsonEncode({
        'waybillCode': cleanCode,
        'dispatcherCode': sess.dispatcherCode,
        'dispatcherName': sess.dispatcherName,
        'blCreateArrival': '0',
      }),
    );

    final addData = jsonDecode(addRes.body) as Map<String, dynamic>;
    if (addData['success'] != true) {
      final errorCode = addData['error']?['code']?.toString();
      final errorMsg =
          addData['error']?['message']?.toString() ?? 'SpeedAF dispatch failed.';
      return {
        'success': false,
        'error_code': errorCode,
        'message': errorMsg,
        'data': null,
      };
    }

    return {
      'success': true,
      'error_code': null,
      'message': 'Package dispatched successfully on SpeedAF.',
      'data': addData['data'],
    };
  }

  /// Upload POD Photo to SpeedAF multipart file endpoint
  Future<String> uploadPodPhoto(Uint8List imageBytes, String filename) async {
    final sess = _currentSession;
    if (sess == null || !sess.isValid) {
      throw Exception('SpeedAF account not connected.');
    }

    final uri = Uri.parse('$baseUrl/manager/file/upload?expiredType=4');
    final request = http.MultipartRequest('POST', uri);

    final headers = _pdaHeaders(sess.accessToken, sess.siteCode);
    headers.remove('Content-Type'); // MultipartRequest sets its own boundary
    request.headers.addAll(headers);

    request.files.add(
      http.MultipartFile.fromBytes(
        'file',
        imageBytes,
        filename: filename.isNotEmpty ? filename : 'pod_image.jpg',
      ),
    );

    final streamedRes = await request.send();
    final res = await http.Response.fromStream(streamedRes);
    final data = jsonDecode(res.body) as Map<String, dynamic>;

    if (res.statusCode != 200 || data['success'] != true) {
      final errorMsg =
          data['error']?['message']?.toString() ?? 'POD photo upload failed.';
      throw Exception(errorMsg);
    }

    final photoUrl = data['data']?.toString();
    if (photoUrl == null || photoUrl.isEmpty) {
      throw Exception('SpeedAF photo reference key not returned.');
    }

    return photoUrl;
  }

  /// Workflow 2: Proof of Delivery (Sign / Deliver Add)
  Future<Map<String, dynamic>> deliverAndSign({
    required String waybillCode,
    required String photoUrl,
    String? signer,
    double? latitude,
    double? longitude,
  }) async {
    final sess = _currentSession;
    if (sess == null || !sess.isValid) {
      throw Exception('SpeedAF account not connected.');
    }

    final cleanCode = waybillCode.trim();
    final headers = _pdaHeaders(sess.accessToken, sess.siteCode);

    final uri = Uri.parse('$baseUrl/manager/pda/sign/deliver/add');
    final body = {
      'waybillCode': cleanCode,
      'photoUrl': photoUrl,
      'pictureType': '1',
      'blApp': '1',
      'signer': signer ?? 'Customer',
      'latitude': latitude ?? 0.0,
      'longitude': longitude ?? 0.0,
      'backWaybillCode': '',
      'exceptionName': '',
      'exceptionType': '',
      'goods': '',
      'localPhoto': '',
      'message': '',
      'operationTime': DateTime.now().toUtc().toIso8601String(),
      'remark': '',
      'returnExchangeMessage': '',
      'returnWaybillCode': '',
      'signCode': '',
      'surplusTakeCodeNum': 0,
      'code': '',
      'relatedWaybillCode': '',
    };

    final res = await http.post(
      uri,
      headers: headers,
      body: jsonEncode(body),
    );

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if (data['success'] != true) {
      final errorCode = data['error']?['code']?.toString();
      final errorMsg =
          data['error']?['message']?.toString() ?? 'SpeedAF delivery sign failed.';
      return {
        'success': false,
        'error_code': errorCode,
        'message': errorMsg,
        'data': null,
      };
    }

    return {
      'success': true,
      'error_code': null,
      'message': 'Delivery confirmed on SpeedAF.',
      'data': data['data'],
    };
  }
}
