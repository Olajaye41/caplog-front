class RideStopModel {
  final int id;
  final int? merchantOrderId;
  final int sequence;
  final String stopType; // 'pickup', 'dropoff'
  final String? name;
  final String? address;
  final double? lat;
  final double? lng;
  final String? phone;
  final String status; // 'pending', 'arrived', 'completed'
  final String? instructions;

  RideStopModel({
    required this.id,
    this.merchantOrderId,
    required this.sequence,
    required this.stopType,
    this.name,
    this.address,
    this.lat,
    this.lng,
    this.phone,
    required this.status,
    this.instructions,
  });

  factory RideStopModel.fromJson(Map<String, dynamic> j) => RideStopModel(
        id: j['id'] is int ? j['id'] : int.tryParse(j['id'].toString()) ?? 0,
        merchantOrderId: j['merchant_order_id'] != null
            ? (j['merchant_order_id'] is int
                ? j['merchant_order_id']
                : int.tryParse(j['merchant_order_id'].toString()))
            : null,
        sequence: j['sequence'] is int
            ? j['sequence']
            : int.tryParse(j['sequence'].toString()) ?? 1,
        stopType: j['stop_type'] ?? 'pickup',
        name: j['name'],
        address: j['address'],
        lat: j['lat'] != null ? (j['lat'] as num).toDouble() : null,
        lng: j['lng'] != null ? (j['lng'] as num).toDouble() : null,
        phone: j['phone'],
        status: j['status'] ?? 'pending',
        instructions: j['instructions'],
      );

  bool get isCompleted => status == 'completed';
  bool get isArrived => status == 'arrived';
  bool get isPending => status == 'pending';
}

class Ride {
  final int id;
  final String status; // requested, accepted, enroute_pickup, on_trip, completed, cancelled
  final String pickupAddress, dropoffAddress;
  final double distanceKm, fare, promoDiscount, total;
  final String? driverName; final double? driverRating;
  final List<RideStopModel> stops;

  Ride({
    required this.id, required this.status,
    required this.pickupAddress, required this.dropoffAddress,
    required this.distanceKm, required this.fare, required this.promoDiscount, required this.total,
    this.driverName, this.driverRating,
    this.stops = const [],
  });

  factory Ride.fromJson(Map<String,dynamic> j)=>Ride(
    id: j['id'], status: j['status'],
    pickupAddress: j['pickup_address'], dropoffAddress: j['dropoff_address'],
    distanceKm: (j['distance_km']??0).toDouble(),
    fare: (j['fare']??0).toDouble(),
    promoDiscount: (j['promo_discount']??0).toDouble(),
    total: (j['total']??0).toDouble(),
    driverName: j['driver_name'], driverRating: j['driver_rating']!=null? (j['driver_rating'] as num).toDouble(): null,
    stops: (j['stops'] is List)
        ? (j['stops'] as List)
            .whereType<Map>()
            .map((s) => RideStopModel.fromJson(Map<String, dynamic>.from(s)))
            .toList()
        : const [],
  );
}
