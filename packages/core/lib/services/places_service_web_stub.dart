import 'places_service.dart';

Future<List<PlaceSuggestion>> searchWeb(
  String query, {
  double? proximityLon,
  double? proximityLat,
  int limit = 6,
}) {
  throw UnsupportedError('Cannot use searchWeb without dart:html or dart:js_interop');
}

Future<PlaceSuggestion?> reverseGeocodeWeb(double longitude, double latitude) {
  throw UnsupportedError('Cannot use reverseGeocodeWeb without dart:html or dart:js_interop');
}
