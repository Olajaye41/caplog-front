import '../api_exception.dart';
export '../user_message.dart';

String userFacingError(
  Object error, {
  String fallback = 'Something went wrong. Please try again.',
}) {
  if (error is ApiException && error.message.trim().isNotEmpty) {
    return error.message;
  }
  final message = error.toString();
  if (message.contains('Invalid response from server') ||
      message.contains('Unexpected token') ||
      message.contains('FormatException')) {
    return 'Unable to load data right now. Please try again.';
  }
  if (message.contains('Failed to fetch') ||
      message.contains('ClientException') ||
      message.contains('SocketException') ||
      message.contains('HandshakeException') ||
      message.contains('TimeoutException')) {
    return 'Network error. Please check your connection.';
  }
  if (message.contains('Unauthorized')) {
    return 'Please log in again.';
  }
  if (message.startsWith('Exception: ')) {
    final stripped = message.substring('Exception: '.length).trim();
    if (stripped.isNotEmpty &&
        !stripped.contains('Exception') &&
        !stripped.contains('Error') &&
        !stripped.contains('{') &&
        !stripped.contains('<')) {
      return stripped;
    }
  }
  return fallback;
}

/// True when [message] (as produced by [userFacingError], or a raw
/// 'Not authenticated' guard string some screens set directly) reflects
/// a missing or expired session rather than a real connectivity problem.
/// Screens use this to show a "Sign in" action instead of "Retry" —
/// retrying a request that's failing for lack of a session just repeats
/// the same failure.
bool isAuthError(String? message) {
  if (message == null) return false;
  final m = message.toLowerCase();
  return m.contains('not authenticated') ||
      m.contains('unauthorized') ||
      m.contains('log in') ||
      m.contains('login') ||
      m.contains('sign in');
}
