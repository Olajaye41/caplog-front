class ApiException implements Exception {
  ApiException(this.message, {this.context});

  final String message;
  final dynamic context;

  @override
  String toString() => message;
}
