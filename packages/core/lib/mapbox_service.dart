import 'dart:convert';
import 'package:http/http.dart' as http;
import 'config.dart';
import 'network_request.dart';

class MapsService {
  static String get _token => CoreConfig.googleMapsApiKey;

  static Future<List<Map<String, dynamic>>> geocode(
    String query, {
    String region = 'ng',
    http.Client? client,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final url = Uri.parse('https://maps.googleapis.com/maps/api/geocode/json')
        .replace(queryParameters: {
      'address': query.trim(),
      'key': _token,
      'language': 'en',
      'region': region,
    });
    final res = ensureSuccessfulResponse(
      await getUriWithSafeRetry(url, client: client, timeout: timeout),
      message: 'Unable to load map data right now. Please try again.',
    );
    final j = jsonDecode(res.body);
    final results = (j['results'] as List?) ?? [];
    return results
        .whereType<Map<String, dynamic>>()
        .map((r) {
          final loc = r['geometry']?['location'] as Map?;
          return {
            'name': r['formatted_address'],
            'lat': (loc?['lat'] as num?)?.toDouble(),
            'lng': (loc?['lng'] as num?)?.toDouble(),
          };
        })
        .where((r) => r['lat'] != null && r['lng'] != null)
        .toList();
  }

  static Future<String?> reverse(
    double lat,
    double lng, {
    http.Client? client,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final url = Uri.parse('https://maps.googleapis.com/maps/api/geocode/json')
        .replace(queryParameters: {
      'latlng': '$lat,$lng',
      'key': _token,
      'language': 'en',
    });
    final res = ensureSuccessfulResponse(
      await getUriWithSafeRetry(url, client: client, timeout: timeout),
      message: 'Unable to load map data right now. Please try again.',
    );
    final j = jsonDecode(res.body);
    final results = (j['results'] as List?) ?? [];
    if (results.isEmpty) return null;
    final first = results.first as Map?;
    return first?['formatted_address']?.toString();
  }

  static Future<Map<String, dynamic>> route({
    required double fromLat,
    required double fromLng,
    required double toLat,
    required double toLng,
    bool alternatives = false,
    http.Client? client,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final url = Uri.parse('https://maps.googleapis.com/maps/api/directions/json')
        .replace(queryParameters: {
      'origin': '$fromLat,$fromLng',
      'destination': '$toLat,$toLng',
      'mode': 'driving',
      'alternatives': alternatives.toString(),
      'key': _token,
    });
    final res = ensureSuccessfulResponse(
      await getUriWithSafeRetry(url, client: client, timeout: timeout),
      message: 'Unable to load map data right now. Please try again.',
    );
    final j = jsonDecode(res.body);
    final routes = (j['routes'] as List?) ?? [];
    if (routes.isEmpty) {
      return {'distance': null, 'duration': null, 'points': <List<double>>[]};
    }
    final r = routes.first as Map?;
    final leg = (r?['legs'] as List?)?.first as Map?;
    final dist = (leg?['distance']?['value'] as num?)?.toDouble();
    final dur = (leg?['duration']?['value'] as num?)?.toDouble();
    final geom = r?['overview_polyline']?['points']?.toString() ?? '';
    final points = decodePolyline(geom);
    return {'distance': dist, 'duration': dur, 'points': points};
  }

  static List<List<double>> decodePolyline(String encoded) {
    int index = 0, lat = 0, lng = 0;
    final coords = <List<double>>[];
    while (index < encoded.length) {
      int shift = 0, result = 0;
      int b;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      final dlat = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      lat += dlat;

      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      final dlng = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      lng += dlng;

      coords.add([lng / 1e5, lat / 1e5]);
    }
    return coords;
  }
}
