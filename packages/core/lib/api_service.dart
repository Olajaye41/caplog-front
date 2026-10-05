import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'api_exception.dart';
import 'config.dart';
import 'network_request.dart';

class ApiService {
  final String? token;
  final http.Client _client;
  final Duration timeout;
  ApiService({
    this.token,
    http.Client? client,
    this.timeout = const Duration(seconds: 30),
  }) : _client = client ?? http.Client();

  static String get baseUrl => CoreConfig.apiBase;

  Uri _uri(String path) {
    final root = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final relativePath = path.startsWith('/') ? path.substring(1) : path;
    return Uri.parse('$root/$relativePath');
  }

  Map<String, String> _headers() => {
        'Accept': 'application/json',
        if (baseUrl.contains('ngrok-free.dev') || baseUrl.contains('ngrok.io'))
          'ngrok-skip-browser-warning': 'true',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Future<dynamic> get(String path) async {
    final res = await getWithSafeRetry(
      request: () => _client.get(_uri(path), headers: _headers()),
      timeout: timeout,
    );
    return _decode(res);
  }

  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    final res = await executeOnce<http.Response>(
      request: () => _client.post(
        _uri(path),
        headers: {..._headers(), 'Content-Type': 'application/json'},
        body: jsonEncode(body),
      ),
      timeout: timeout,
    );
    return _decode(res);
  }

  /// Multipart file upload helper
  Future<dynamic> uploadFile(
    String path, {
    required Uint8List bytes,
    required String filename,
    required String fieldName,
    Map<String, String>? fields,
  }) async {
    final request = http.MultipartRequest('POST', _uri(path))
      ..headers.addAll(_headers());

    if (fields != null) {
      request.fields.addAll(fields);
    }

    final multipartFile =
        http.MultipartFile.fromBytes(fieldName, bytes, filename: filename);
    request.files.add(multipartFile);

    final res = await executeOnce<http.Response>(
      request: () async {
        final streamed = await _client.send(request);
        return http.Response.fromStream(streamed);
      },
      timeout: timeout,
    );

    return _decode(res);
  }

  dynamic _decode(http.Response res) {
    dynamic j;
    if (res.body.isNotEmpty) {
      try {
        j = jsonDecode(res.body);
      } catch (_) {
        throw ApiException(
          'Invalid response from server',
          context: {'status': res.statusCode},
        );
      }
    }
    if (res.statusCode >= 400) {
      final message = j is Map<String, dynamic> && j['message'] is String
          ? j['message'] as String
          : 'Request failed';
      throw ApiException(message, context: {'status': res.statusCode});
    }
    return j;
  }
}
