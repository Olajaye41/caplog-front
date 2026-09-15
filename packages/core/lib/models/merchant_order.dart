enum MerchantOrderStatus {
  pending,
  confirmed,
  preparing,
  readyForPickup,
  pickedUp,
  delivered,
  cancelled,
  declined;

  static MerchantOrderStatus fromString(String s) {
    final result = switch (s) {
      'confirmed' => confirmed,
      'preparing' => preparing,
      'ready_for_pickup' => readyForPickup,
      'picked_up' => pickedUp,
      'delivered' => delivered,
      'cancelled' => cancelled,
      'declined' => declined,
      _ => null,
    };
    if (result == null) {
      debugPrint('[MerchantOrder] Warning: Unknown status "$s", using fallback pending');
      return pending;
    }
    return result;
  }
}

class MerchantOrder {
  final int id;
  final int merchantId;
  final String merchantName;
  final MerchantOrderStatus status;
  final List<MerchantOrderItem> items;
  final double subtotal, orderAmount, deliveryFee, total;
  final String deliveryAddress;
  final String? specialInstructions;
  final int? estimatedPrepMinutes;
  final int? rideId;
  final Map<String, dynamic>? ride;
  final DateTime createdAt;
  final DateTime? confirmedAt;
  final String? groupReference;
  final bool isGroupPrimary;
  final double? groupDeliveryFee;
  final bool requiresPrescription;
  final String? prescriptionPhotoUrl;
  final String prescriptionStatus;
  final String? pharmacistNotes;
  final String paymentStatus;
  final String? paymentMethod;
  final String? paymentReference;

  MerchantOrder({
    required this.id,
    required this.merchantId,
    required this.merchantName,
    required this.status,
    required this.items,
    required this.subtotal,
    required this.orderAmount,
    required this.deliveryFee,
    required this.total,
    required this.deliveryAddress,
    this.specialInstructions,
    this.estimatedPrepMinutes,
    this.rideId,
    this.ride,
    required this.createdAt,
    this.confirmedAt,
    this.groupReference,
    this.isGroupPrimary = true,
    this.groupDeliveryFee,
    this.requiresPrescription = false,
    this.prescriptionPhotoUrl,
    this.prescriptionStatus = 'none',
    this.pharmacistNotes,
    this.paymentStatus = 'pending',
    this.paymentMethod,
    this.paymentReference,
  });

  bool get isPaid => paymentStatus == 'paid';

  bool get isPrescriptionApproved =>
      !requiresPrescription || prescriptionStatus == 'approved';

  /// Whether this order requires kitchen/artisan preparation time.
  /// False for instant fulfillment, off-the-shelf goods, or 0 minutes prep.
  bool get requiresPrep {
    if (estimatedPrepMinutes != null) {
      return estimatedPrepMinutes! > 0;
    }
    if (items.isNotEmpty) {
      return items.any((i) => i.requiresPrep);
    }
    return true;
  }

  /// True when the order is ready for pickup immediately without kitchen preparation.
  bool get isReadyImmediately => estimatedPrepMinutes == 0;

  /// Max suggested prep minutes among items in the order.
  int get suggestedPrepMinutes {
    if (items.isEmpty) return 0;
    int maxMins = 0;
    for (final item in items) {
      if (item.requiresPrep && item.prepTimeMinutes > maxMins) {
        maxMins = item.prepTimeMinutes;
      }
    }
    return maxMins;
  }

  factory MerchantOrder.fromJson(Map<String, dynamic> j) {
    return MerchantOrder(
      id: j['id'] is int
          ? j['id']
          : (int.tryParse(j['id']?.toString() ?? '0') ?? 0),
      merchantId: j['merchant_id'] is int
          ? j['merchant_id']
          : (int.tryParse(j['merchant_id']?.toString() ?? '0') ?? 0),
      merchantName: j['merchant_name']?.toString() ??
          (j['merchant'] is Map
              ? j['merchant']['business_name']?.toString() ?? 'Merchant'
              : 'Merchant'),
      status: MerchantOrderStatus.fromString(j['status']?.toString() ?? ''),
      items: (j['items'] as List? ?? [])
          .whereType<Map>()
          .map((i) => MerchantOrderItem.fromJson(Map<String, dynamic>.from(i)))
          .toList(),
      subtotal: double.tryParse(j['subtotal']?.toString() ?? '0') ?? 0.0,
      orderAmount: double.tryParse(
            (j['order_amount'] ?? j['subtotal'] ?? '0').toString(),
          ) ??
          0.0,
      deliveryFee: double.tryParse(j['delivery_fee']?.toString() ?? '0') ?? 0.0,
      total: double.tryParse(j['total']?.toString() ?? '0') ?? 0.0,
      deliveryAddress: j['delivery_address']?.toString() ?? '',
      specialInstructions: j['special_instructions']?.toString(),
      estimatedPrepMinutes: j['estimated_prep_minutes'] is int
          ? j['estimated_prep_minutes']
          : int.tryParse(j['estimated_prep_minutes']?.toString() ?? ''),
      rideId: j['ride_id'] != null
          ? (j['ride_id'] is int
              ? j['ride_id']
              : int.tryParse(j['ride_id'].toString()))
          : null,
      ride: j['ride'] is Map ? Map<String, dynamic>.from(j['ride']) : null,
      createdAt: j['created_at'] != null
          ? DateTime.tryParse(j['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
      confirmedAt: j['confirmed_at'] != null
          ? DateTime.tryParse(j['confirmed_at'].toString())
          : null,
      groupReference: j['group_reference']?.toString(),
      isGroupPrimary: j['is_group_primary'] == true ||
          j['is_group_primary'] == 1 ||
          j['is_group_primary']?.toString() == '1' ||
          j['is_group_primary']?.toString() == 'true',
      groupDeliveryFee: j['group_delivery_fee'] != null
          ? double.tryParse(j['group_delivery_fee'].toString())
          : null,
      requiresPrescription: j['requires_prescription'] == true ||
          j['requires_prescription'] == 1 ||
          j['requires_prescription']?.toString() == '1' ||
          j['requires_prescription']?.toString() == 'true',
      prescriptionPhotoUrl: (j['prescription_photo_url'] ?? j['prescription_photo_path'])?.toString(),
      prescriptionStatus: j['prescription_status']?.toString() ?? 'none',
      pharmacistNotes: j['pharmacist_notes']?.toString(),
      paymentStatus: j['payment_status']?.toString() ?? 'pending',
      paymentMethod: j['payment_method_id']?.toString() ?? j['payment_method']?.toString(),
      paymentReference: j['payment_reference']?.toString(),
    );
  }
}

class MerchantOrderItem {
  final int id;
  final String name;
  final double price;
  final int quantity;
  final String? notes;
  final Map<String, dynamic>? itemSnapshot;

  MerchantOrderItem({
    required this.id,
    required this.name,
    required this.price,
    required this.quantity,
    this.notes,
    Map<String, dynamic>? itemSnapshot,
    bool? requiresPrep,
    int? prepTimeMinutes,
  }) : itemSnapshot = _buildItemSnapshot(itemSnapshot, requiresPrep, prepTimeMinutes);

  static Map<String, dynamic>? _buildItemSnapshot(
    Map<String, dynamic>? itemSnapshot,
    bool? requiresPrep,
    int? prepTimeMinutes,
  ) {
    if (requiresPrep == null && prepTimeMinutes == null) return itemSnapshot;
    final map = Map<String, dynamic>.from(itemSnapshot ?? {});
    if (requiresPrep != null) map['requires_prep'] = requiresPrep;
    if (prepTimeMinutes != null) map['prep_time_minutes'] = prepTimeMinutes;
    return map;
  }

  /// Whether this individual item requires preparation time.
  bool get requiresPrep {
    if (itemSnapshot != null) {
      if (itemSnapshot!.containsKey('requires_prep')) {
        final rp = itemSnapshot!['requires_prep'];
        return rp == true || rp?.toString() == '1' || rp?.toString() == 'true';
      }
      if (itemSnapshot!.containsKey('prep_time_minutes') ||
          itemSnapshot!.containsKey('prep_minutes')) {
        final pm = int.tryParse(
            (itemSnapshot!['prep_time_minutes'] ??
                    itemSnapshot!['prep_minutes'])
                ?.toString() ??
                '');
        if (pm != null && pm == 0) return false;
      }
    }
    return true;
  }

  /// Prep time for this item in minutes (0 if no prep required).
  int get prepTimeMinutes {
    if (!requiresPrep) return 0;
    if (itemSnapshot != null) {
      final val =
          itemSnapshot!['prep_time_minutes'] ?? itemSnapshot!['prep_minutes'];
      if (val is int) return val;
      return int.tryParse(val?.toString() ?? '') ?? 0;
    }
    return 0;
  }

  factory MerchantOrderItem.fromJson(Map<String, dynamic> j) =>
      MerchantOrderItem(
        id: j['id'] != null
            ? (j['id'] is int ? j['id'] : int.tryParse(j['id'].toString()) ?? 0)
            : (int.tryParse(j['menu_item_id']?.toString() ?? '0') ?? 0),
        name: j['name']?.toString() ?? '',
        price: double.tryParse(j['price']?.toString() ?? '0') ?? 0.0,
        quantity: j['quantity'] is int
            ? j['quantity']
            : (int.tryParse(j['quantity']?.toString() ?? '1') ?? 1),
        notes: j['notes']?.toString(),
        itemSnapshot: j['item_snapshot'] is Map
            ? Map<String, dynamic>.from(j['item_snapshot'])
            : null,
      );
}
