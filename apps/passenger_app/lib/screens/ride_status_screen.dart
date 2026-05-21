// import 'package:flutter/material.dart';
// import 'package:provider/provider.dart';
// import 'package:core/ride_provider.dart';
// import 'package:core/theme.dart';

// class RideStatusScreen extends StatelessWidget {
//   const RideStatusScreen({super.key});

//   @override
//   Widget build(BuildContext context) {
//     final rp = context.watch<RideProvider>();
//     final ride = rp.current;

//     return ResponsiveScaffold(
//       appBar: AppBar(title: const Text('Ride Status')),
//       body: Padding(
//         padding: const EdgeInsets.all(16),
//         child: ride == null
//             ? const Center(child: Text('No active ride'))
//             : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
//                 AppCard(
//                     child: Column(
//                         crossAxisAlignment: CrossAxisAlignment.start,
//                         children: [
//                       Text('Ride #${ride.id}',
//                           style: const TextStyle(
//                               fontWeight: FontWeight.w700, fontSize: 18)),
//                       const SizedBox(height: 6),
//                       Text('Status: ${ride.status}'),
//                       if (ride.fare != null)
//                         Text('Fare: ₦${ride.fare!.toStringAsFixed(2)}'),
//                       if (ride.distanceKm != null)
//                         Text(
//                             'Distance: ${ride.distanceKm!.toStringAsFixed(2)} km'),
//                     ])),
//                 const SizedBox(height: 12),
//                 AppCard(
//                     child: Column(
//                         crossAxisAlignment: CrossAxisAlignment.start,
//                         children: [
//                       const Text('Pickup',
//                           style: TextStyle(fontWeight: FontWeight.w600)),
//                       Text(ride.pickupAddress ??
//                           '${ride.pickupLat}, ${ride.pickupLng}'),
//                       const SizedBox(height: 8),
//                       const Text('Drop-off',
//                           style: TextStyle(fontWeight: FontWeight.w600)),
//                       Text(ride.dropoffAddress ??
//                           '${ride.dropoffLat}, ${ride.dropoffLng}'),
//                     ])),
//                 const Spacer(),
//                 AppButton(
//                     label: 'Back to Home',
//                     onPressed: () => Navigator.pop(context)),
//               ]),
//       ),
//     );
//   }
// }
