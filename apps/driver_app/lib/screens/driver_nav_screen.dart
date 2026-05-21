// import 'package:flutter/material.dart';
// import 'package:flutter_mapbox_navigation/flutter_mapbox_navigation.dart';

// /// Simple wrapper around the native Mapbox navigation UI.
// class DriverNavScreen extends StatefulWidget {
//   const DriverNavScreen({super.key});

//   @override
//   State<DriverNavScreen> createState() => _DriverNavScreenState();
// }

// class _DriverNavScreenState extends State<DriverNavScreen> {
//   late final MapBoxNavigation _navigation;
//   late final MapBoxOptions _options;

//   bool _isNavigating = false;
//   String _instruction = 'Preparing route...';

//   @override
//   void initState() {
//     super.initState();
//     _navigation = MapBoxNavigation.instance;
//     _options = MapBoxOptions(
//       mode: MapBoxNavigationMode.drivingWithTraffic,
//       simulateRoute: false,
//       enableRefresh: true,
//       allowsUTurnAtWayPoints: false,
//       alternatives: true,
//       language: 'en',
//       units: VoiceUnits.metric,
//       bannerInstructionsEnabled: true,
//       voiceInstructionsEnabled: true,
//     );

//     _navigation.registerRouteEventListener(_onRouteEvent);
//     WidgetsBinding.instance.addPostFrameCallback((_) => _startNavigation());
//   }

//   @override
//   void dispose() {
//     _navigation.finishNavigation();
//     super.dispose();
//   }

//   Future<void> _startNavigation() async {
//     // TODO: replace with actual pickup/dropoff coordinates from state.
//     final pickup = WayPoint(name: 'Pickup', latitude: 6.5244, longitude: 3.3792);
//     final drop =
//         WayPoint(name: 'Drop-off', latitude: 6.4654, longitude: 3.4064);

//     setState(() => _isNavigating = true);
//     await _navigation.startNavigation(
//       wayPoints: [pickup, drop],
//       options: _options,
//     );
//   }

//   void _onRouteEvent(RouteEvent event) {
//     switch (event.eventType) {
//       case MapBoxEvent.progress_change:
//         final progress = event.data as RouteProgressEvent?;
//         final instruction = progress?.currentStepInstruction;
//         if (instruction != null) {
//           setState(() => _instruction = instruction);
//         }
//         break;
//       case MapBoxEvent.navigation_running:
//         setState(() => _isNavigating = true);
//         break;
//       case MapBoxEvent.navigation_finished:
//       case MapBoxEvent.navigation_cancelled:
//         setState(() {
//           _isNavigating = false;
//           _instruction = 'Navigation ended';
//         });
//         break;
//       case MapBoxEvent.on_arrival:
//       default:
//         break;
//     }
//   }

//   @override
//   Widget build(BuildContext context) {
//     return ResponsiveScaffold(
//       appBar: AppBar(title: const Text('Turn-by-turn Navigation')),
//       body: Center(
//         child: Column(
//           mainAxisAlignment: MainAxisAlignment.center,
//           children: [
//             Text(
//               _instruction,
//               textAlign: TextAlign.center,
//               style: const TextStyle(fontSize: 16),
//             ),
//             const SizedBox(height: 16),
//             ElevatedButton(
//               onPressed: _isNavigating ? null : _startNavigation,
//               child: Text(_isNavigating ? 'Navigating...' : 'Start again'),
//             ),
//             const SizedBox(height: 8),
//             ElevatedButton(
//               onPressed: _isNavigating ? _navigation.finishNavigation : null,
//               child: const Text('End navigation'),
//             ),
//           ],
//         ),
//       ),
//     );
//   }
// }
