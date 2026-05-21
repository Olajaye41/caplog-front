import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';


import 'directions_service.dart';

Future<DirectionsResult?> getRouteWeb({
  required double fromLon,
  required double fromLat,
  required double toLon,
  required double toLat,
}) async {
  final google = globalContext['google'] as JSObject?;
  if (google == null) {
    throw Exception('Google Maps JS API not loaded');
  }
  final maps = google['maps'] as JSObject?;
  if (maps == null) {
    throw Exception('Google Maps JS API not loaded');
  }
  final directionsServiceCtor = maps['DirectionsService'] as JSFunction?;
  if (directionsServiceCtor == null) {
    throw Exception('Google Maps DirectionsService unavailable');
  }

  final service = directionsServiceCtor.callAsConstructor<JSObject>();

  final request = {
    'origin': {'lat': fromLat, 'lng': fromLon},
    'destination': {'lat': toLat, 'lng': toLon},
    'travelMode': 'DRIVING',
    'provideRouteAlternatives': false,
  }.jsify();

  final completer = Completer<JSAny?>();
  final callback = ((JSAny? result, JSAny? status) {
    var statusText = (status as JSString?)?.toDart ?? status?.toString();
    if (statusText == null && result != null && result.isA<JSString>()) {
      statusText = (result as JSString).toDart;
    }
    if (statusText == null || statusText != 'OK') {
      // Provide more helpful error message
      final errorMsg = statusText == 'ZERO_RESULTS'
          ? 'No route found between the selected locations. Please verify both pickup and destination are set correctly.'
          : 'Directions error: ${statusText ?? 'Unknown error'}';
      completer.completeError(Exception(errorMsg));
      return;
    }
    completer.complete(result);
  }).toJS;
  final routeMethod = service['route'] as JSFunction;
  routeMethod.callAsFunction(service, request, callback);

  final resultAny = await completer.future;
  if (resultAny == null) {
    throw Exception('Directions error: Empty response');
  }
  if (resultAny.isA<JSString>()) {
    throw Exception('Directions error: ${(resultAny as JSString).toDart}');
  }
  if (!resultAny.isA<JSObject>()) {
    throw Exception('Directions error: Invalid response');
  }
  final resultObj = resultAny as JSObject;
  final routes = resultObj['routes'] as JSArray<JSAny?>?;
  if (routes == null || routes.length == 0) {
    throw Exception('Directions response missing routes');
  }
  final firstRoute = routes[0] as JSObject?;
  if (firstRoute == null) throw Exception('Directions response missing routes');

  final overviewPolylineAny = firstRoute['overview_polyline'];
  String encoded = '';
  if (overviewPolylineAny != null) {
    if (overviewPolylineAny.isA<JSString>()) {
      // If overview_polyline is directly a string
      encoded = (overviewPolylineAny as JSString).toDart;
    } else if (overviewPolylineAny.isA<JSObject>()) {
      // If overview_polyline is an object with a 'points' property
      final overviewPolyline = overviewPolylineAny as JSObject;
      final pointsAny = overviewPolyline['points'];
      if (pointsAny != null && pointsAny.isA<JSString>()) {
        encoded = (pointsAny as JSString).toDart;
      }
    }
  }
  if (encoded.isEmpty) {
    throw Exception('Directions response missing polyline');
  }

  final legs = firstRoute['legs'] as JSArray<JSAny?>?;
  final leg = legs == null || legs.length == 0 ? null : legs[0] as JSObject?;

  double distanceMeters = 0.0;
  double durationSeconds = 0.0;
  String? instruction;
  final steps = <DirectionsStep>[];

  if (leg != null) {
    final distance = leg['distance'] as JSObject?;
    final duration = leg['duration'] as JSObject?;
    final distanceValue = distance == null
        ? null
        : (distance['value'] as JSNumber?)?.toDartDouble;
    final durationValue = duration == null
        ? null
        : (duration['value'] as JSNumber?)?.toDartDouble;
    distanceMeters = distanceValue ?? 0.0;
    durationSeconds = durationValue ?? 0.0;

    final rawSteps = leg['steps'] as JSArray<JSAny?>?;
    if (rawSteps != null && rawSteps.length > 0) {
      for (var i = 0; i < rawSteps.length; i++) {
        final raw = rawSteps[i] as JSObject?;
        if (raw == null) continue;
        final rawInstruction =
            (raw['html_instructions'] as JSString?)?.toDart;
        if (rawInstruction == null || rawInstruction.isEmpty) continue;
        final cleaned = DirectionsService.stripHtml(rawInstruction);
        if (cleaned.isEmpty) continue;
        final distanceObj = raw['distance'] as JSObject?;
        final distanceValue = distanceObj == null
            ? null
            : (distanceObj['value'] as JSNumber?)?.toDartDouble;
        final distanceText = distanceObj == null
            ? null
            : (distanceObj['text'] as JSString?)?.toDart;
        final endLocation = raw['end_location'] as JSObject?;
        final endLat = endLocation == null
            ? null
            : (endLocation['lat'] as JSNumber?)?.toDartDouble;
        final endLon = endLocation == null
            ? null
            : (endLocation['lng'] as JSNumber?)?.toDartDouble;
        if (endLat == null || endLon == null) continue;
        steps.add(DirectionsStep(
          instruction: cleaned,
          distanceMeters: distanceValue ?? 0.0,
          distanceText: distanceText,
          endLat: endLat,
          endLon: endLon,
        ));
      }
      if (steps.isNotEmpty) {
        instruction = steps.first.instruction;
      }
    }
  }

  final decodedCoords = DirectionsService.decodePolyline(encoded);

  return DirectionsResult(
    coordinates: decodedCoords,
    distanceMeters: distanceMeters,
    durationSeconds: durationSeconds,
    instruction: instruction,
    steps: steps,
  );
}
