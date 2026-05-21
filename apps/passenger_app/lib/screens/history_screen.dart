import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/history_provider.dart';
import 'package:core/auth_provider.dart';
import 'package:core/models.dart';
import 'package:core/ui_primitives.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _S();
}

class _S extends State<HistoryScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await HistoryProvider(context.read<AuthProvider>())
          .fetch(role: 'passenger');
      setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final hp = HistoryProvider(context.read<AuthProvider>());
    return ResponsiveScaffold(
      appBar: AppBar(title: const Text('History')),
      body: FutureBuilder(
        future: hp.fetch(role: 'passenger'),
        builder: (c, s) {
          final items = hp.rides;
          if (s.connectionState == ConnectionState.waiting && items.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          if (items.isEmpty) return const Center(child: Text('No rides yet'));
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (_, i) {
              final r = items[i];
              final status = r.status.toLowerCase();
              final enabled = status != 'completed';
              return SurfaceCard(
                padding: EdgeInsets.zero,
                child: ListTile(
                  title: Text('Ride #${r.id} - ${r.status} - ${r.rideType}'),
                  subtitle: Text(
                      '${r.pickupAddress ?? r.pickupLat}, ${r.dropoffAddress ?? r.dropoffLat}'),
                  trailing: Text(r.fare != null
                      ? 'NGN ${r.fare!.toStringAsFixed(0)}'
                      : '--'),
                  onTap: enabled ? () => _handleRideTap(r, status) : null,
                ),
              );
            },
          );
        },
      ),
    );
  }

  void _handleRideTap(RideModel ride, String status) {
    final normalized = status.trim().toLowerCase();
    if (normalized == 'completed') return;
    final args = {'ride': _rideToMap(ride)};
    if (normalized == 'requested') {
      Navigator.pushNamed(context, '/ride-select', arguments: args);
    } else {
      Navigator.pushNamed(context, '/live-tracking', arguments: args);
    }
  }

  Map<String, dynamic> _rideToMap(RideModel ride) => {
        'id': ride.id,
        'status': ride.status,
        'ride_type': ride.rideType,
        'pickup_address': ride.pickupAddress,
        'dropoff_address': ride.dropoffAddress,
        'pickup_lat': ride.pickupLat,
        'pickup_lng': ride.pickupLng,
        'dropoff_lat': ride.dropoffLat,
        'dropoff_lng': ride.dropoffLng,
        'distance_km': ride.distanceKm,
        'fare': ride.fare,
        'total': ride.fare,
      };
}
