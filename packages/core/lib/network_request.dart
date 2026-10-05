import 'dart:async';

import 'package:http/http.dart' as http;

import 'api_exception.dart';
import 'network_error.dart';

const _timeoutMessage =
    'The connection is taking longer than expected. Check your internet and try again.';
const _transportMessage =
    'Unable to reach the server. Check your internet and try again.';
const _retryDelay = Duration(milliseconds: 500);
const _temporaryStatuses = {502, 503, 504};

Future<http.Response> getUriWithSafeRetry(
  Uri uri, {
  http.Client? client,
  Map<String, String>? headers,
  Duration timeout = const Duration(seconds: 30),
}) async {
  final transport = client ?? http.Client();
  try {
    return await getWithSafeRetry(
      request: () => transport.get(uri, headers: headers),
      timeout: timeout,
    );
  } finally {
    if (client == null) transport.close();
  }
}

http.Response ensureSuccessfulResponse(
  http.Response response, {
  required String message,
}) {
  if (response.statusCode >= 400) {
    throw ApiException(message, context: {'status': response.statusCode});
  }
  return response;
}

Future<http.Response> getWithSafeRetry({
  required Future<http.Response> Function() request,
  required Duration timeout,
}) async {
  for (var attempt = 0; attempt < 2; attempt++) {
    try {
      final response = await request().timeout(timeout);
      if (attempt == 0 && _temporaryStatuses.contains(response.statusCode)) {
        await Future<void>.delayed(_retryDelay);
        continue;
      }
      return response;
    } on TimeoutException {
      throw ApiException(_timeoutMessage);
    } catch (error) {
      if (!isTransportError(error)) rethrow;
      if (attempt == 0) {
        await Future<void>.delayed(_retryDelay);
        continue;
      }
      throw ApiException(_transportMessage);
    }
  }
  throw StateError('unreachable');
}

Future<T> executeOnce<T>({
  required Future<T> Function() request,
  required Duration timeout,
}) async {
  try {
    return await request().timeout(timeout);
  } on TimeoutException {
    throw ApiException(_timeoutMessage);
  } catch (error) {
    if (isTransportError(error)) throw ApiException(_transportMessage);
    rethrow;
  }
}
