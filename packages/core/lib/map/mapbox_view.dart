// import 'package:flutter/material.dart';
// import 'package:mapbox_gl/mapbox_gl.dart';

// // NOTE: You'll insert your Mapbox access token + initial camera position.

// class SharedMapboxView extends StatefulWidget {
//   final LatLng initial;
//   final bool showUserLocation;
//   const SharedMapboxView({
//     super.key,
//     required this.initial,
//     this.showUserLocation = true,
//   });

//   @override
//   State<SharedMapboxView> createState() => _SharedMapboxViewState();
// }

// class _SharedMapboxViewState extends State<SharedMapboxView> {
//   MapboxMapController? controller;

//   @override
//   Widget build(BuildContext context) {
//     return ClipRRect(
//       borderRadius: BorderRadius.circular(16),
//       child: SizedBox(
//         height: 240,
//         child: MapboxMap(
//           accessToken: "YOUR_MAPBOX_ACCESS_TOKEN", // <-- put your token here
//           initialCameraPosition: CameraPosition(
//             target: widget.initial,
//             zoom: 14.0,
//           ),
//           myLocationEnabled: widget.showUserLocation,
//           myLocationTrackingMode: MyLocationTrackingMode.Tracking,
//           onMapCreated: (c) => controller = c,
//         ),
//       ),
//     );
//   }
// }
