import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'config.dart';

class ApiService {
  final String? token;
  ApiService({this.token});

  static String get baseUrl => CoreConfig.apiBase;

  Uri _uri(String path) => Uri.parse('$baseUrl/$path');

  Map<String, String> _headers() => {
        'Accept': 'application/json',
        if (baseUrl.contains('ngrok-free.dev') || baseUrl.contains('ngrok.io'))
          'ngrok-skip-browser-warning': 'true',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Future<dynamic> get(String path) async {
    final res = await http.get(_uri(path), headers: _headers());
    return _decode(res);
  }

  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    final res = await http.post(_uri(path),
        headers: {..._headers(), 'Content-Type': 'application/json'},
        body: jsonEncode(body));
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

    final streamed = await request.send();
    final res = await http.Response.fromStream(streamed);

    return _decode(res);
  }

  dynamic _decode(http.Response res) {
    dynamic j;
    if (res.body.isNotEmpty) {
      try {
        j = jsonDecode(res.body);
      } catch (_) {
        final snippet =
            res.body.length > 200 ? res.body.substring(0, 200) : res.body;
        throw Exception(
          'Invalid response from server (status ${res.statusCode}). '
          'Body: $snippet',
        );
      }
    }
    if (res.statusCode >= 400) throw j ?? res.body;
    return j;
  }
}
