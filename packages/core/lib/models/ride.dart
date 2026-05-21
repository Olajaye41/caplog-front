class Ride {
  final int id;
  final String status; // requested, accepted, enroute_pickup, on_trip, completed, cancelled
  final String pickupAddress, dropoffAddress;
  final double distanceKm, fare, promoDiscount, total;
  final String? driverName; final double? driverRating;

  Ride({
    required this.id, required this.status,
    required this.pickupAddress, required this.dropoffAddress,
    required this.distanceKm, required this.fare, required this.promoDiscount, required this.total,
    this.driverName, this.driverRating,
  });

  factory Ride.fromJson(Map<String,dynamic> j)=>Ride(
    id: j['id'], status: j['status'],
    pickupAddress: j['pickup_address'], dropoffAddress: j['dropoff_address'],
    distanceKm: (j['distance_km']??0).toDouble(),
    fare: (j['fare']??0).toDouble(),
    promoDiscount: (j['promo_discount']??0).toDouble(),
    total: (j['total']??0).toDouble(),
    driverName: j['driver_name'], driverRating: j['driver_rating']!=null? (j['driver_rating'] as num).toDouble(): null,
  );
}
