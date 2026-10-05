import 'dart:convert';
import 'package:http/http.dart' as http;
import 'api_exception.dart';
import 'auth_repository.dart';
import 'network_request.dart';

class ApiClient {
  final String baseUrl;
  final String? authToken;
  final http.Client _client;
  final Duration timeout;

  ApiClient({
    required this.baseUrl,
    this.authToken,
    http.Client? client,
    this.timeout = const Duration(seconds: 30),
  }) : _client = client ?? http.Client();

  Map<String, String> _headers() {
    final h = {
      'Content-Type': 'application/json',
      'Accept': 'application/json'
    };
    if (baseUrl.contains('ngrok-free.dev') || baseUrl.contains('ngrok.io')) {
      // Skip ngrok browser warning interstitial for API requests.
      h['ngrok-skip-browser-warning'] = 'true';
    }
    final token = authToken ?? AuthRepository.instance.token;
    if (token != null) h['Authorization'] = 'Bearer $token';
    return h;
  }

  Uri _uri(String path) {
    final root = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final relativePath = path.startsWith('/') ? path.substring(1) : path;
    return Uri.parse('$root/$relativePath');
  }

  Future<dynamic> get(String path) async {
    final r = await getWithSafeRetry(
      request: () => _client.get(_uri(path), headers: _headers()),
      timeout: timeout,
    );
    return _decode(r);
  }

  Future<dynamic> post(String path, Map<String, dynamic> body) async {
    final r = await executeOnce<http.Response>(
      request: () => _client.post(
        _uri(path),
        headers: _headers(),
        body: jsonEncode(body),
      ),
      timeout: timeout,
    );
    return _decode(r);
  }

  Future<dynamic> postMultipart(
      String path, Map<String, String> fields,
      {List<http.MultipartFile> files = const []}) async {
    final request = http.MultipartRequest('POST', _uri(path));
    final token = authToken ?? AuthRepository.instance.token;
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    request.headers['Accept'] = 'application/json';
    if (baseUrl.contains('ngrok-free.dev') || baseUrl.contains('ngrok.io')) {
      request.headers['ngrok-skip-browser-warning'] = 'true';
    }
    request.fields.addAll(fields);
    request.files.addAll(files);
    final streamed = await _client.send(request).timeout(timeout);
    final r = await http.Response.fromStream(streamed);
    return _decode(r);
  }

  Future<dynamic> put(String path, Map<String, dynamic> body) async {
    final r = await executeOnce<http.Response>(
      request: () => _client.put(
        _uri(path),
        headers: _headers(),
        body: jsonEncode(body),
      ),
      timeout: timeout,
    );
    return _decode(r);
  }

  Future<dynamic> delete(String path) async {
    final r = await executeOnce<http.Response>(
      request: () => _client.delete(_uri(path), headers: _headers()),
      timeout: timeout,
    );
    return _decode(r);
  }

  Future<dynamic> _decode(http.Response r) async {
    dynamic d;
    if (r.body.isNotEmpty) {
      try {
        d = jsonDecode(r.body);
      } catch (_) {
        // Non-JSON (often HTML error pages) should surface a clearer message.
        throw ApiException(
          'Invalid response from server',
          context: {'status': r.statusCode},
        );
      }
    }
    if (r.statusCode == 401) {
      // clear auth on unauthorized
      await AuthRepository.instance.clear();
      AuthRepository.instance.onUnauthorized?.call();
      final message = _extractMessage(d);
      throw ApiException(
        message == 'Request failed' ? 'Unauthorized' : message,
        context: {'status': r.statusCode},
      );
    }
    if (r.statusCode >= 400) {
      final message = _extractMessage(d);
      throw ApiException(message, context: d);
    }
    return d;
  }

  String _extractMessage(dynamic body) {
    if (body is Map<String, dynamic>) {
      final errors = body['errors'];
      if (errors is Map && errors.isNotEmpty) {
        final first = errors.values.first;
        if (first is List && first.isNotEmpty) return first.first.toString();
      }
      final message = body['message'];
      if (message is String && message.isNotEmpty) return message;
    }
    if (body is String && body.isNotEmpty) return body;
    return 'Request failed';
  }
}
