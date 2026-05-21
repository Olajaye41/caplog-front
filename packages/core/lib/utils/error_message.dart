import '../api_exception.dart';

String userFacingError(Object error) {
  if (error is ApiException) {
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
      message.contains('SocketException')) {
    return 'Network error. Please check your connection.';
  }
  if (message.contains('Unauthorized')) {
    return 'Please log in again.';
  }
  return message;
}
