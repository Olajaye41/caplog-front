import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:core/theme.dart';

class RouteOverlay {
  const RouteOverlay({
    required this.polylines,
    required this.markers,
    this.bounds,
  });

  final Set<Polyline> polylines;
  final Set<Marker> markers;
  final LatLngBounds? bounds;

  static const empty =
      RouteOverlay(polylines: <Polyline>{}, markers: <Marker>{});
}

/// Represents a colored sub-segment of a route polyline (e.g. for traffic flow).
class RouteTrafficSegment {
  const RouteTrafficSegment({
    required this.startIndex,
    required this.endIndex,
    required this.color,
  });

  final int startIndex;
  final int endIndex;
  final Color color;
}

/// Shared helper that renders a Google Maps style route preview (colored line
/// with a white casing plus pickup/drop-off pins). Feed it coordinates from
/// DirectionsService.getRoute().
class RouteLayer {
  static RouteOverlay buildRoute(
    List<List<double>> lineCoords, {
    Color? primaryColor,
    List<RouteTrafficSegment>? trafficSegments,
  }) {
    if (lineCoords.isEmpty) return RouteOverlay.empty;

    final points = lineCoords
        .where((pair) => pair.length >= 2)
        .map((pair) => LatLng(pair[1], pair[0]))
        .toList();

    if (points.length < 2) return RouteOverlay.empty;

    final casing = Polyline(
      polylineId: const PolylineId('route-casing'),
      points: points,
      width: 9,
      color: Colors.white.withValues(alpha: 0.85),
      startCap: Cap.roundCap,
      endCap: Cap.roundCap,
      jointType: JointType.round,
    );

    final polylines = <Polyline>{casing};

    if (trafficSegments != null && trafficSegments.isNotEmpty) {
      for (var i = 0; i < trafficSegments.length; i++) {
        final seg = trafficSegments[i];
        final start = seg.startIndex.clamp(0, points.length - 1);
        final end = (seg.endIndex + 1).clamp(start + 1, points.length);
        if (start < end) {
          final segPoints = points.sublist(start, end);
          if (segPoints.length >= 2) {
            polylines.add(
              Polyline(
                polylineId: PolylineId('route-segment-$i'),
                points: segPoints,
                width: 6,
                color: seg.color,
                startCap: Cap.roundCap,
                endCap: Cap.roundCap,
                jointType: JointType.round,
              ),
            );
          }
        }
      }
    } else {
      polylines.add(
        Polyline(
          polylineId: const PolylineId('route-primary'),
          points: points,
          width: 6,
          color: primaryColor ?? AppTheme.primary,
          startCap: Cap.roundCap,
          endCap: Cap.roundCap,
          jointType: JointType.round,
        ),
      );
    }

    final origin = points.first;
    final destination = points.last;
    final markers = <Marker>{
      Marker(
        markerId: const MarkerId('route-origin'),
        position: origin,
        icon: BitmapDescriptor.defaultMarkerWithHue(
          BitmapDescriptor.hueGreen,
        ),
      ),
      Marker(
        markerId: const MarkerId('route-destination'),
        position: destination,
        icon: BitmapDescriptor.defaultMarkerWithHue(
          BitmapDescriptor.hueRed,
        ),
      ),
    };

    final bounds = boundsForRoute(points);
    return RouteOverlay(
      polylines: polylines,
      markers: markers,
      bounds: bounds,
    );
  }

  static LatLngBounds? boundsForRoute(List<LatLng> points) {
    if (points.isEmpty) return null;
    var minLat = points.first.latitude;
    var maxLat = points.first.latitude;
    var minLng = points.first.longitude;
    var maxLng = points.first.longitude;

    for (final point in points) {
      if (point.latitude < minLat) minLat = point.latitude;
      if (point.latitude > maxLat) maxLat = point.latitude;
      if (point.longitude < minLng) minLng = point.longitude;
      if (point.longitude > maxLng) maxLng = point.longitude;
    }

    return LatLngBounds(
      southwest: LatLng(minLat, minLng),
      northeast: LatLng(maxLat, maxLng),
    );
  }

  static CameraUpdate? cameraUpdateForRoute(
    List<List<double>> lineCoords, {
    double padding = 80,
  }) {
    final points = lineCoords
        .where((pair) => pair.length >= 2)
        .map((pair) => LatLng(pair[1], pair[0]))
        .toList();
    if (points.isEmpty) return null;
    final bounds = boundsForRoute(points);
    if (bounds == null) return null;
    return CameraUpdate.newLatLngBounds(bounds, padding);
  }
}


