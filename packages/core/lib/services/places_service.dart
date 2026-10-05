import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config.dart';
import '../network_request.dart';
import '../utils/safe_map.dart';
import 'places_service_web_stub.dart'
    if (dart.library.js_interop) 'places_service_web.dart';

class PlaceSuggestion {
  PlaceSuggestion({
    required this.label,
    required this.placeName,
    required this.longitude,
    required this.latitude,
  });

  final String label;
  final String placeName;
  final double longitude;
  final double latitude;

  factory PlaceSuggestion.fromGeocodeResult(Map<String, dynamic> result) {
    final geometry = safeMap(result['geometry']);
    final location = safeMap(geometry['location']);
    final lat = (location['lat'] as num?)?.toDouble() ?? 0.0;
    final lng = (location['lng'] as num?)?.toDouble() ?? 0.0;
    
    final formattedAddress = result['formatted_address']?.toString() ?? '';
    final name = result['name']?.toString();
    final components = (result['address_components'] as List?) ?? [];
    
    final placeName = formatPlaceName(
      formattedAddress: formattedAddress,
      name: name,
      components: components,
    );

    return PlaceSuggestion(
      label: formattedAddress.isNotEmpty ? formattedAddress : placeName,
      placeName: placeName,
      longitude: lng,
      latitude: lat,
    );
  }

  static String formatPlaceName({
    required String formattedAddress,
    String? name,
    List<dynamic> components = const [],
  }) {
    final excludedTexts = <String>{};
    for (final comp in components) {
      final c = safeMap(comp is Map ? comp : null);
      final types = (c['types'] as List?) ?? [];
      final longName = c['long_name']?.toString();
      final shortName = c['short_name']?.toString();

      // Exclude city, state, country, and postal code
      if (types.contains('locality') ||
          types.contains('administrative_area_level_1') ||
          types.contains('administrative_area_level_2') ||
          types.contains('country') ||
          types.contains('postal_code')) {
        if (longName != null) excludedTexts.add(longName.toLowerCase());
        if (shortName != null) excludedTexts.add(shortName.toLowerCase());
      }
    }

    final parts = formattedAddress.split(',').map((p) => p.trim()).toList();
    final keptParts = <String>[];

    for (final part in parts) {
      // Exclude plus codes (e.g. 5PG3+WP)
      if (RegExp(r'^[A-Z0-9]{4,8}\+').hasMatch(part)) continue;

      final lowerPart = part.toLowerCase();
      bool shouldExclude = excludedTexts.contains(lowerPart);

      if (!shouldExclude) {
        for (final excluded in excludedTexts) {
          if (lowerPart.startsWith(excluded) || lowerPart.endsWith(excluded)) {
            final remainder = lowerPart.replaceAll(excluded, '').trim();
            // If remainder is just digits or whitespace, it's likely a zip + city or similar
            if (remainder.isEmpty || RegExp(r'^\d+$').hasMatch(remainder)) {
              shouldExclude = true;
              break;
            }
          }
        }
      }

      if (!shouldExclude) {
        keptParts.add(part);
      }
    }

    // Prepend POI name if available and not already starting the address
    if (name != null && name.isNotEmpty) {
      if (keptParts.isEmpty ||
          !keptParts.first.toLowerCase().contains(name.toLowerCase())) {
        keptParts.insert(0, name);
      }
    }

    if (keptParts.isEmpty) {
      final filteredFallback = parts
          .where((p) => !RegExp(r'^[A-Z0-9]{4,30}\+').hasMatch(p))
          .join(', ');
      return filteredFallback.isNotEmpty
          ? filteredFallback
          : (name ?? '');
    }

    return keptParts.toSet().join(', ');
  }
}

class PlacesService {
  PlacesService(
    String accessToken, {
    http.Client? client,
    Duration timeout = const Duration(seconds: 30),
  })  : accessToken =
            accessToken.isNotEmpty ? accessToken : CoreConfig.googleMapsApiKey,
        _client = client,
        _timeout = timeout;

  final String accessToken;
  final http.Client? _client;
  final Duration _timeout;
  static const String _defaultRegion = 'ng';
  static const String _defaultCountry = 'ng';
  static const int _defaultRadiusMeters = 50000;

  Future<List<PlaceSuggestion>> search(
    String query, {
    double? proximityLon,
    double? proximityLat,
    int limit = 6,
  }) async {
    if (kIsWeb) {
      return searchWeb(
        query,
        proximityLon: proximityLon,
        proximityLat: proximityLat,
        limit: limit,
      );
    }
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    final predictions = await _autocomplete(
      trimmed,
      proximityLon: proximityLon,
      proximityLat: proximityLat,
      limit: limit,
    );

    if (predictions.isNotEmpty) {
      final futures = predictions.map((prediction) async {
        final placeId = prediction['place_id']?.toString();
        final description = prediction['description']?.toString();
        final structured =
            safeMap(prediction['structured_formatting'] as Map?);
        final mainText = structured['main_text']?.toString();
        final secondaryText = structured['secondary_text']?.toString();
        final labelParts = <String>[
          if (mainText != null && mainText.trim().isNotEmpty) mainText,
          if (secondaryText != null && secondaryText.trim().isNotEmpty)
            secondaryText,
        ];
        final label = labelParts.isNotEmpty
            ? labelParts.join(' • ')
            : (description ?? 'Unknown place');

        if (placeId == null || placeId.isEmpty) {
          return _geocodeSingle(description ?? trimmed, labelOverride: label);
        }

        final details = await _placeDetails(placeId, labelOverride: label);
        if (details != null) return details;

        return _geocodeSingle(description ?? trimmed, labelOverride: label);
      }).toList();

      final resolved = await Future.wait(futures);
      final suggestions = resolved
          .whereType<PlaceSuggestion>()
          .where((suggestion) =>
              suggestion.longitude != 0.0 || suggestion.latitude != 0.0)
          .toList();

      if (suggestions.isNotEmpty) {
        if (suggestions.length > limit && limit > 0) {
          return suggestions.take(limit).toList();
        }
        return suggestions;
      }
    }

    return _geocodeSearch(trimmed, limit: limit);
  }

  Future<List<Map<String, dynamic>>> _autocomplete(
    String query, {
    double? proximityLon,
    double? proximityLat,
    int limit = 6,
  }) async {
    final params = <String, String>{
      'input': query,
      'key': accessToken,
      'language': 'en',
      'components': 'country:$_defaultCountry',
      'region': _defaultRegion,
    };
    if (proximityLon != null && proximityLat != null) {
      params['location'] = '$proximityLat,$proximityLon';
      params['radius'] = '$_defaultRadiusMeters';
    }

    final uri = Uri.parse(
      'https://maps.googleapis.com/maps/api/place/autocomplete/json',
    ).replace(queryParameters: params);

    final response = ensureSuccessfulResponse(
      await getUriWithSafeRetry(uri, client: _client, timeout: _timeout),
      message: 'Unable to search locations right now. Please try again.',
    );

    final decoded = safeMap(jsonDecode(response.body));
    final status = decoded['status']?.toString();
    if (status == 'ZERO_RESULTS') return const [];
    if (status != null && status != 'OK') return const [];

    final predictions = decoded['predictions'];
    if (predictions is List) {
      final typed = predictions.whereType<Map<String, dynamic>>().toList();
      if (typed.length > limit && limit > 0) {
        return typed.take(limit).toList();
      }
      return typed;
    }
    return const [];
  }

  Future<PlaceSuggestion?> _placeDetails(
    String placeId, {
    String? labelOverride,
  }) async {
    final params = <String, String>{
      'place_id': placeId,
      'fields': 'geometry,name,formatted_address,address_components',
      'key': accessToken,
      'language': 'en',
    };
    final uri = Uri.parse(
      'https://maps.googleapis.com/maps/api/place/details/json',
    ).replace(queryParameters: params);

    final response = await getUriWithSafeRetry(
      uri,
      client: _client,
      timeout: _timeout,
    );
    if (response.statusCode >= 400) return null;

    final decoded = safeMap(jsonDecode(response.body));
    final status = decoded['status']?.toString();
    if (status != null && status != 'OK') return null;

    final result = decoded['result'];
    if (result is Map<String, dynamic>) {
      final suggestion = PlaceSuggestion.fromGeocodeResult(result);
      if (labelOverride != null && labelOverride.trim().isNotEmpty) {
        return PlaceSuggestion(
          label: labelOverride,
          placeName: suggestion.placeName,
          longitude: suggestion.longitude,
          latitude: suggestion.latitude,
        );
      }
      return suggestion;
    }
    return null;
  }

  Future<List<PlaceSuggestion>> _geocodeSearch(
    String query, {
    int limit = 6,
  }) async {
    final params = <String, String>{
      'address': query,
      'key': accessToken,
      'language': 'en',
      'region': _defaultRegion,
      'components': 'country:$_defaultCountry',
    };
    final uri = Uri.parse(
      'https://maps.googleapis.com/maps/api/geocode/json',
    ).replace(queryParameters: params);

    final response = ensureSuccessfulResponse(
      await getUriWithSafeRetry(uri, client: _client, timeout: _timeout),
      message: 'Unable to search locations right now. Please try again.',
    );

    final decoded = safeMap(jsonDecode(response.body));
    final results = decoded['results'];
    if (results is List) {
      final suggestions = results
          .whereType<Map<String, dynamic>>()
          .map(PlaceSuggestion.fromGeocodeResult)
          .where((suggestion) =>
              suggestion.longitude != 0.0 || suggestion.latitude != 0.0)
          .toList();
      if (suggestions.length > limit && limit > 0) {
        return suggestions.take(limit).toList();
      }
      return suggestions;
    }
    return const [];
  }

  Future<PlaceSuggestion?> _geocodeSingle(
    String query, {
    String? labelOverride,
  }) async {
    final results = await _geocodeSearch(query, limit: 1);
    if (results.isEmpty) return null;
    final suggestion = results.first;
    if (labelOverride != null && labelOverride.trim().isNotEmpty) {
      return PlaceSuggestion(
        label: labelOverride,
        placeName: suggestion.placeName,
        longitude: suggestion.longitude,
        latitude: suggestion.latitude,
      );
    }
    return suggestion;
  }

  Future<PlaceSuggestion?> reverseGeocode(
    double longitude,
    double latitude, {
    int limit = 1,
  }) async {
    if (kIsWeb) {
      return reverseGeocodeWeb(longitude, latitude);
    }
    final params = <String, String>{
      'latlng': '$latitude,$longitude',
      'key': accessToken,
      'language': 'en',
      'result_type': 'street_address|premise|subpremise|route|neighborhood',
      'location_type': 'ROOFTOP|RANGE_INTERPOLATED|GEOMETRIC_CENTER',
    };
    final uri = Uri.parse(
      'https://maps.googleapis.com/maps/api/geocode/json',
    ).replace(queryParameters: params);

    try {
      final response = await getUriWithSafeRetry(
        uri,
        client: _client,
        timeout: _timeout,
      );
      if (response.statusCode >= 400) {
        return null;
      }
      final decoded = safeMap(jsonDecode(response.body));
      final results = decoded['results'];
      if (results is List && results.isNotEmpty) {
        // Prefer street addresses over generic locations
        for (final result in results) {
          if (result is Map<String, dynamic>) {
            final types = result['types'] as List?;
            if (types != null &&
                (types.contains('street_address') ||
                 types.contains('premise') ||
                 types.contains('subpremise'))) {
              final suggestion = PlaceSuggestion.fromGeocodeResult(result);
              if (suggestion.longitude != 0.0 || suggestion.latitude != 0.0) {
                return suggestion;
              }
            }
          }
        }

        // Fallback to first result if no street address found
        final firstResult = results.first;
        if (firstResult is Map<String, dynamic>) {
          final suggestion = PlaceSuggestion.fromGeocodeResult(firstResult);
          if (suggestion.longitude != 0.0 || suggestion.latitude != 0.0) {
            return suggestion;
          }
        }
      }
    } catch (_) {
      // ignore
    }
    return null;
  }
}
