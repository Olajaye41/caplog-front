export 'models/ride.dart';
export 'models/user.dart';
export 'models/wallet.dart';
export 'models/merchant.dart';
export 'models/menu_item.dart';
export 'models/merchant_order.dart';

class RideModel {
  final int id;
  final double pickupLat, pickupLng, dropoffLat, dropoffLng;
  final String status, rideType;
  final double? fare, distanceKm;
  final String? pickupAddress, dropoffAddress;
  RideModel({
    required this.id,
    required this.pickupLat,
    required this.pickupLng,
    required this.dropoffLat,
    required this.dropoffLng,
    required this.status,
    required this.rideType,
    this.fare,
    this.distanceKm,
    this.pickupAddress,
    this.dropoffAddress,
  });
  factory RideModel.fromJson(Map j) => RideModel(
        id: j['id'],
        pickupLat: (j['pickup_lat'] as num).toDouble(),
        pickupLng: (j['pickup_lng'] as num).toDouble(),
        dropoffLat: (j['dropoff_lat'] as num).toDouble(),
        dropoffLng: (j['dropoff_lng'] as num).toDouble(),
        status: j['status'] ?? 'searching',
        rideType: j['ride_type'] ?? 'economy',
        fare: j['fare'] != null ? (j['fare'] as num).toDouble() : null,
        distanceKm: j['distance_km'] != null
            ? (j['distance_km'] as num).toDouble()
            : null,
        pickupAddress: j['pickup_address'],
        dropoffAddress: j['dropoff_address'],
      );
}

