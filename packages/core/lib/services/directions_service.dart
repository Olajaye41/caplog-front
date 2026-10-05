import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config.dart';
import '../network_request.dart';
import '../utils/safe_map.dart';
import 'directions_service_web_stub.dart'
    if (dart.library.html) 'directions_service_web.dart';

/// Result from requesting a Google Maps driving route.
class DirectionsResult {
  const DirectionsResult({
    required this.coordinates,
    required this.distanceMeters,
    required this.durationSeconds,
    this.instruction,
    this.steps = const <DirectionsStep>[],
  });

  final List<List<double>> coordinates;
  final double distanceMeters;
  final double durationSeconds;
  final String? instruction;
  final List<DirectionsStep> steps;
}

class DirectionsStep {
  const DirectionsStep({
    required this.instruction,
    required this.distanceMeters,
    this.distanceText,
    required this.endLat,
    required this.endLon,
    this.maneuver,
  });

  final String instruction;
  final double distanceMeters;
  final String? distanceText;
  final double endLat;
  final double endLon;
  final String? maneuver;
}

/// Lightweight Google Maps Directions wrapper.
/// Pass lon/lat pairs.
class DirectionsService {
  final String accessToken;
  final http.Client? _client;
  final Duration _timeout;

  DirectionsService(
    String accessToken, {
    http.Client? client,
    Duration timeout = const Duration(seconds: 30),
  })  : accessToken =
            accessToken.isNotEmpty ? accessToken : CoreConfig.googleMapsApiKey,
        _client = client,
        _timeout = timeout;

  Future<DirectionsResult> getRoute({
    required double fromLon,
    required double fromLat,
    required double toLon,
    required double toLat,
  }) async {
    if (kIsWeb) {
      final webResult = await getRouteWeb(
        fromLon: fromLon,
        fromLat: fromLat,
        toLon: toLon,
        toLat: toLat,
      );
      if (webResult != null) return webResult;
    }
    final url = Uri.parse(
      'https://maps.googleapis.com/maps/api/directions/json',
    ).replace(queryParameters: {
      'origin': '$fromLat,$fromLon',
      'destination': '$toLat,$toLon',
      'mode': 'driving',
      'alternatives': 'false',
      'key': accessToken,
    });

    final res = ensureSuccessfulResponse(
      await getUriWithSafeRetry(url, client: _client, timeout: _timeout),
      message: 'Unable to load directions right now. Please try again.',
    );
    final decoded = jsonDecode(res.body);
    final data = safeMap(decoded);
    final routes = data['routes'] as List<dynamic>?;
    if (routes == null || routes.isEmpty) {
      throw Exception('Directions response missing routes');
    }
    final route = safeMap(routes.first);
    final overview = safeMap(route['overview_polyline']);
    final encoded = overview['points']?.toString() ?? '';
    final coords = <List<double>>[];
    String? instruction;
    final steps = <DirectionsStep>[];
    final legs = route['legs'] as List<dynamic>?;
    final leg = (legs != null && legs.isNotEmpty) ? safeMap(legs.first) : null;
    if (leg != null) {
      final rawSteps = leg['steps'] as List<dynamic>?;
      if (rawSteps != null) {
        for (final raw in rawSteps) {
          final stepMap = safeMap(raw);

          final stepPolyline = safeMap(stepMap['polyline']);
          final stepEncoded = stepPolyline['points']?.toString();
          if (stepEncoded != null && stepEncoded.isNotEmpty) {
            coords.addAll(decodePolyline(stepEncoded));
          }

          final rawInstruction = stepMap['html_instructions'];
          if (rawInstruction == null) continue;
          final cleaned = stripHtml(rawInstruction.toString());
          if (cleaned.isEmpty) continue;
          final distanceMap = safeMap(stepMap['distance']);
          final distanceMeters =
              (distanceMap['value'] as num?)?.toDouble() ?? 0.0;
          final distanceText = distanceMap['text']?.toString();
          final endLocation = safeMap(stepMap['end_location']);
          final endLat = (endLocation['lat'] as num?)?.toDouble();
          final endLon = (endLocation['lng'] as num?)?.toDouble();
          final maneuver = stepMap['maneuver']?.toString();
          if (endLat == null || endLon == null) continue;
          steps.add(DirectionsStep(
            instruction: cleaned,
            distanceMeters: distanceMeters,
            distanceText: distanceText,
            endLat: endLat,
            endLon: endLon,
            maneuver: maneuver,
          ));
        }
        if (steps.isNotEmpty) {
          instruction = steps.first.instruction;
        }
      }
    }

    if (coords.isEmpty && encoded.isNotEmpty) {
      coords.addAll(decodePolyline(encoded));
    }

    final distance =
        (safeMap(leg?['distance'])['value'] as num?)?.toDouble() ?? 0.0;
    final duration =
        (safeMap(leg?['duration'])['value'] as num?)?.toDouble() ?? 0.0;
    return DirectionsResult(
      coordinates: coords,
      distanceMeters: distance,
      durationSeconds: duration,
      instruction: instruction,
      steps: steps,
    );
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
      // Zigzag decoding: if LSB is 1, value is negative
      final dlat = (result & 1) != 0 ? -(result >> 1) - 1 : (result >> 1);
      lat += dlat;

      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      // Zigzag decoding: if LSB is 1, value is negative
      final dlng = (result & 1) != 0 ? -(result >> 1) - 1 : (result >> 1);
      lng += dlng;

      final decodedLng = lng / 1e5;
      final decodedLat = lat / 1e5;

      coords.add([decodedLng, decodedLat]);
    }
    return coords;
  }

  static String stripHtml(String input) {
    return input.replaceAll(RegExp(r'<[^>]*>'), '').trim();
  }
}
