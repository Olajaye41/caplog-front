enum MerchantOrderStatus {
  pending, confirmed, preparing, readyForPickup,
  pickedUp, delivered, cancelled, declined;

  static MerchantOrderStatus fromString(String s) => switch (s) {
    'confirmed' => confirmed,
    'preparing' => preparing,
    'ready_for_pickup' => readyForPickup,
    'picked_up' => pickedUp,
    'delivered' => delivered,
    'cancelled' => cancelled,
    'declined' => declined,
    _ => pending,
  };
}

class MerchantOrder {
  final int id;
  final int merchantId;
  final String merchantName;
  final MerchantOrderStatus status;
  final List<MerchantOrderItem> items;
  final double subtotal, deliveryFee, total;
  final String deliveryAddress;
  final String? specialInstructions;
  final int? estimatedPrepMinutes;
  final int? rideId;
  final Map<String, dynamic>? ride;
  final DateTime createdAt;
  final DateTime? confirmedAt;

  MerchantOrder({
    required this.id,
    required this.merchantId,
    required this.merchantName,
    required this.status,
    required this.items,
    required this.subtotal,
    required this.deliveryFee,
    required this.total,
    required this.deliveryAddress,
    this.specialInstructions,
    this.estimatedPrepMinutes,
    this.rideId,
    this.ride,
    required this.createdAt,
    this.confirmedAt,
  });

  factory MerchantOrder.fromJson(Map<String, dynamic> j) {
    return MerchantOrder(
      id: j['id'] is String ? int.parse(j['id']) : j['id'],
      merchantId: j['merchant_id'] is String ? int.parse(j['merchant_id']) : j['merchant_id'],
      merchantName: j['merchant_name'] ?? 'Merchant',
      status: MerchantOrderStatus.fromString(j['status']),
      items: (j['items'] as List? ?? [])
          .map((i) => MerchantOrderItem.fromJson(Map<String, dynamic>.from(i)))
          .toList(),
      subtotal: double.tryParse(j['subtotal'].toString()) ?? 0.0,
      deliveryFee: double.tryParse(j['delivery_fee'].toString()) ?? 0.0,
      total: double.tryParse(j['total'].toString()) ?? 0.0,
      deliveryAddress: j['delivery_address'] ?? '',
      specialInstructions: j['special_instructions'],
      estimatedPrepMinutes: j['estimated_prep_minutes'],
      rideId: j['ride_id'] == null ? null : (j['ride_id'] is String ? int.parse(j['ride_id']) : j['ride_id']),
      ride: j['ride'],
      createdAt: DateTime.parse(j['created_at']),
      confirmedAt: j['confirmed_at'] != null ? DateTime.parse(j['confirmed_at']) : null,
    );
  }
}

class MerchantOrderItem {
  final int id;
  final String name;
  final double price;
  final int quantity;
  final String? notes;

  MerchantOrderItem({
    required this.id,
    required this.name,
    required this.price,
    required this.quantity,
    this.notes,
  });

  factory MerchantOrderItem.fromJson(Map<String, dynamic> j) => MerchantOrderItem(
    id: j['id'] is String ? int.parse(j['id']) : (j['id'] as int),
    name: j['name']?.toString() ?? '',
    price: double.tryParse(j['price'].toString()) ?? 0.0,
    quantity: j['quantity'] is String ? int.parse(j['quantity']) : (j['quantity'] as int? ?? 1),
    notes: j['notes'],
  );
}
