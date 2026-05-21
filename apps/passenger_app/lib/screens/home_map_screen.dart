// import 'dart:async';
// import 'package:flutter/material.dart';
// import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';

// class HomeMapScreen extends StatefulWidget {
//   const HomeMapScreen({super.key});

//   @override
//   State<HomeMapScreen> createState() => _HomeMapScreenState();
// }

// class _HomeMapScreenState extends State<HomeMapScreen> {
//   MapboxMap? _map;
//   PointAnnotationManager? _pointMgr;
//   PolylineAnnotationManager? _lineMgr;

//   // Lagos sample coordinates; wire these to your own state.
//   final Point _pickup = Point(
//     coordinates: Position.named(lng: 3.3792, lat: 6.5244),
//   );
//   final Point _drop = Point(
//     coordinates: Position.named(lng: 3.4064, lat: 6.4654),
//   );

//   @override
//   Widget build(BuildContext context) {
//     return ResponsiveScaffold(
//       appBar: AppBar(title: const Text('Home')),
//       body: MapWidget(
//         key: const ValueKey('mapWidget'),
//         cameraOptions: CameraOptions(
//           center: Point(
//             coordinates: Position.named(lng: 3.3890, lat: 6.50),
//           ),
//           zoom: 11.0,
//         ),
//         styleUri: MapboxStyles.MAPBOX_STREETS,
//         onMapCreated: _onMapCreated,
//       ),
//       floatingActionButton: FloatingActionButton.extended(
//         onPressed: _fitToRoute,
//         label: const Text('Fit route'),
//         icon: const Icon(Icons.alt_route),
//       ),
//     );
//   }

//   Future<void> _onMapCreated(MapboxMap mapboxMap) async {
//     _map = mapboxMap;

//     _pointMgr ??= await _map!.annotations.createPointAnnotationManager();
//     _lineMgr ??= await _map!.annotations.createPolylineAnnotationManager();

//     await _addPoint(_pickup, const Color(0xFF10B981)); // green
//     await _addPoint(_drop, const Color(0xFFEF4444)); // red

//     await _lineMgr!.create(
//       PolylineAnnotationOptions(
//         geometry: LineString(
//           coordinates: <Position>[
//             _pickup.coordinates,
//             _drop.coordinates,
//           ],
//         ),
//         lineColor: AppTheme.primary.toARGB32(),
//         lineWidth: 4.0,
//       ),
//     );

//     await _fitToRoute();
//   }

//   Future<void> _addPoint(Point point, Color color) async {
//     await _pointMgr!.create(
//       PointAnnotationOptions(
//         geometry: point,
//         iconColor: color.toARGB32(),
//         iconSize: 1.2,
//       ),
//     );
//   }

//   Future<void> _fitToRoute() async {
//     final map = _map;
//     if (map == null) return;

//     final Point southwest = Point(
//       coordinates: Position.named(
//         lng: _min(_pickup.coordinates.lng, _drop.coordinates.lng).toDouble(),
//         lat: _min(_pickup.coordinates.lat, _drop.coordinates.lat).toDouble(),
//       ),
//     );
//     final Point northeast = Point(
//       coordinates: Position.named(
//         lng: _max(_pickup.coordinates.lng, _drop.coordinates.lng).toDouble(),
//         lat: _max(_pickup.coordinates.lat, _drop.coordinates.lat).toDouble(),
//       ),
//     );

//     final MbxEdgeInsets padding =
//         MbxEdgeInsets(top: 80, left: 24, bottom: 160, right: 24);
//     final CameraOptions targetCamera = await map.cameraForCoordinateBounds(
//       CoordinateBounds(
//         southwest: southwest,
//         northeast: northeast,
//         infiniteBounds: false,
//       ),
//       padding,
//       null,
//       null,
//       null,
//       null,
//     );

//     await map.flyTo(
//       targetCamera,
//       MapAnimationOptions(duration: 800),
//     );
//   }

//   double _min(num a, num b) => a < b ? a.toDouble() : b.toDouble();
//   double _max(num a, num b) => a > b ? a.toDouble() : b.toDouble();

//   @override
//   void dispose() {
//     if (_pointMgr != null) {
//       unawaited(_map?.annotations.removeAnnotationManager(_pointMgr!));
//     }
//     if (_lineMgr != null) {
//       unawaited(_map?.annotations.removeAnnotationManager(_lineMgr!));
//     }
//     super.dispose();
//   }
// }


