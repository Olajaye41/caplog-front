import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'places_service.dart';

Future<List<PlaceSuggestion>> searchWeb(
  String query, {
  double? proximityLon,
  double? proximityLat,
  int limit = 6,
}) async {
  final google = globalContext['google'] as JSObject?;
  if (google == null) return const [];
  final maps = google['maps'] as JSObject?;
  if (maps == null) return const [];
  final places = maps['places'] as JSObject?;
  if (places == null) return const [];

  final autocompleteCtor = places['AutocompleteService'] as JSFunction?;
  if (autocompleteCtor == null) return const [];
  final autocompleteService = autocompleteCtor.callAsConstructor<JSObject>();

  final getPredictions =
      autocompleteService['getPlacePredictions'] as JSFunction;

  final request = {
    'input': query,
    'componentRestrictions': {'country': 'ng'},
  }.jsify() as JSObject;

  if (proximityLon != null && proximityLat != null) {
    final latLngCtor = maps['LatLng'] as JSFunction;
    final location = latLngCtor.callAsConstructor<JSObject>(
        proximityLat.toJS, proximityLon.toJS);
    request['location'] = location;
    request['radius'] = 50000.toJS;
  }

  final completer = Completer<List<JSObject>>();

  final callback = (JSArray<JSObject>? predictions, JSString? status) {
    if (status?.toDart == 'OK' && predictions != null) {
      final list = <JSObject>[];
      for (var i = 0; i < predictions.length; i++) {
        list.add(predictions[i]);
      }
      completer.complete(list);
    } else {
      completer.complete([]);
    }
  }.toJS;

  getPredictions.callAsFunction(autocompleteService, request, callback);

  final predictions = await completer.future;
  if (predictions.isEmpty) return const [];

  final resultLimit = predictions.length > limit ? limit : predictions.length;
  final suggestions = <PlaceSuggestion>[];

  // We need a PlacesService instance to get details
  // Note: PlacesService needs an HTML element or a Map instance.
  // We'll try to use the map if available or just a dummy div.
  final doc = globalContext['document'] as JSObject;
  final dummyDiv = doc.callMethod('createElement'.toJS, 'div'.toJS) as JSObject;
  final placesServiceCtor = places['PlacesService'] as JSFunction;
  final placesService = placesServiceCtor.callAsConstructor<JSObject>(dummyDiv);
  final getDetails = placesService['getDetails'] as JSFunction;

  for (var i = 0; i < resultLimit; i++) {
    final prediction = predictions[i];
    final placeId = (prediction['place_id'] as JSString).toDart;
    final description = (prediction['description'] as JSString).toDart;

    final detailCompleter = Completer<PlaceSuggestion?>();
    final detailsRequest = {
      'placeId': placeId,
      'fields': ['geometry', 'name', 'formatted_address', 'address_components']
          .jsify(),
    }.jsify() as JSObject;

    final detailCallback = (JSObject? result, JSString? status) {
      if (status?.toDart == 'OK' && result != null) {
        final res = result;
        final geometry = res['geometry'] as JSObject?;
        final location = geometry?['location'] as JSObject?;
        final lat =
            (location?.callMethod('lat'.toJS) as JSNumber?)?.toDartDouble ??
                0.0;
        final lng =
            (location?.callMethod('lng'.toJS) as JSNumber?)?.toDartDouble ??
                0.0;
        final name = (res['name'] as JSString?)?.toDart ?? description;
        final address =
            (res['formatted_address'] as JSString?)?.toDart ?? description;
        final componentsJS = res['address_components'] as JSArray?;
        final components = componentsJS?.dartify() as List? ?? [];

        final placeName = PlaceSuggestion.formatPlaceName(
          formattedAddress: address,
          name: name,
          components: components,
        );

        detailCompleter.complete(PlaceSuggestion(
          label: address,
          placeName: placeName,
          longitude: lng,
          latitude: lat,
        ));
      } else {
        detailCompleter.complete(null);
      }
    }.toJS;

    getDetails.callAsFunction(placesService, detailsRequest, detailCallback);

    final suggestion = await detailCompleter.future;
    if (suggestion != null) {
      suggestions.add(suggestion);
    }
  }

  return suggestions;
}

Future<PlaceSuggestion?> reverseGeocodeWeb(
    double longitude, double latitude) async {
  final google = globalContext['google'] as JSObject?;
  if (google == null) return null;
  final maps = google['maps'] as JSObject?;
  if (maps == null) return null;

  final geocoderCtor = maps['Geocoder'] as JSFunction?;
  if (geocoderCtor == null) return null;
  final geocoder = geocoderCtor.callAsConstructor<JSObject>();
  final geocode = geocoder['geocode'] as JSFunction;

  final request = {
    'location': {'lat': latitude, 'lng': longitude}.jsify(),
  }.jsify() as JSObject;

  final completer = Completer<PlaceSuggestion?>();

  final callback = (JSArray<JSObject>? results, JSString? status) {
    if (status?.toDart == 'OK' && results != null && results.length > 0) {
      final res = results[0];
      final geometry = res['geometry'] as JSObject?;
      final location = geometry?['location'] as JSObject?;
      final lat =
          (location?.callMethod('lat'.toJS) as JSNumber?)?.toDartDouble ??
              latitude;
      final lng =
          (location?.callMethod('lng'.toJS) as JSNumber?)?.toDartDouble ??
              longitude;
      final address =
          (res['formatted_address'] as JSString?)?.toDart ?? 'Unknown place';
      final componentsJS = res['address_components'] as JSArray?;
      final components = componentsJS?.dartify() as List? ?? [];

      final placeName = PlaceSuggestion.formatPlaceName(
        formattedAddress: address,
        components: components,
      );

      completer.complete(PlaceSuggestion(
        label: address,
        placeName: placeName,
        longitude: lng,
        latitude: lat,
      ));
    } else {
      completer.complete(null);
    }
  }.toJS;

  geocode.callAsFunction(geocoder, request, callback);
  return completer.future;
}
