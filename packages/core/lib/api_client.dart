import 'dart:convert';
import 'package:http/http.dart' as http;
import 'api_exception.dart';
import 'auth_repository.dart';

class ApiClient {
  final String baseUrl; final String? authToken;
  ApiClient({required this.baseUrl, this.authToken});

  Map<String,String> _headers(){
    final h={'Content-Type':'application/json','Accept':'application/json'};
    if (baseUrl.contains('ngrok-free.dev') || baseUrl.contains('ngrok.io')) {
      // Skip ngrok browser warning interstitial for API requests.
      h['ngrok-skip-browser-warning'] = 'true';
    }
    final token = authToken ?? AuthRepository.instance.token;
    if(token!=null) h['Authorization']='Bearer $token';
    return h;
  }

  Future<dynamic> get(String path) async {
    final r = await http.get(Uri.parse('$baseUrl$path'), headers:_headers());
    return _decode(r);
  }
  Future<dynamic> post(String path, Map<String,dynamic> body) async {
    final r = await http.post(Uri.parse('$baseUrl$path'), headers:_headers(), body: jsonEncode(body));
    return _decode(r);
  }
  Future<dynamic> put(String path, Map<String,dynamic> body) async {
    final r = await http.put(Uri.parse('$baseUrl$path'), headers:_headers(), body: jsonEncode(body));
    return _decode(r);
  }
  Future<dynamic> delete(String path) async {
    final r = await http.delete(Uri.parse('$baseUrl$path'), headers:_headers());
    return _decode(r);
  }

  dynamic _decode(http.Response r){
    dynamic d;
    if (r.body.isNotEmpty) {
      try {
        d = jsonDecode(r.body);
      } catch (_) {
        // Non-JSON (often HTML error pages) should surface a clearer message.
        final snippet = r.body.length > 200 ? r.body.substring(0, 200) : r.body;
        throw ApiException(
          'Invalid response from server',
          context: {
            'status': r.statusCode,
            'body': snippet,
          },
        );
      }
    }
    if(r.statusCode==401){
      // clear auth on unauthorized
      AuthRepository.instance.clear();
      AuthRepository.instance.onUnauthorized?.call();
      final message = _extractMessage(d);
      throw Exception(message == 'Request failed' ? 'Unauthorized' : message);
    }
    if(r.statusCode>=400){
      final message = _extractMessage(d);
      throw ApiException(message, context: d);
    }
    return d;
  }

  String _extractMessage(dynamic body){
    if(body is Map<String,dynamic>){
      final errors = body['errors'];
      if(errors is Map && errors.isNotEmpty){
        final first = errors.values.first;
        if(first is List && first.isNotEmpty) return first.first.toString();
      }
      final message = body['message'];
      if(message is String && message.isNotEmpty) return message;
    }
    if(body is String && body.isNotEmpty) return body;
    return 'Request failed';
  }
}
