import 'dart:convert';
import 'package:flutter/foundation.dart';

import '../utils/bool_parse.dart';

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
      'pending' => pending,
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
  /// Server-computed: still preparing well past its estimate, so the customer may cancel for a refund.
  final bool isOverdue;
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
  final String? authorizationUrl;
  final DateTime? paidAt;
  final int? autoDeclineMinutes;
  /// Whether this order requires explicit merchant acceptance before the customer is asked to pay.
  final bool acceptanceRequired;
  /// 'not_required' | 'pending' | 'accepted' | 'declined'
  final String acceptanceStatus;
  final DateTime? acceptedAt;
  final String? verificationCode;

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
    this.isOverdue = false,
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
    this.authorizationUrl,
    this.paidAt,
    this.autoDeclineMinutes,
    this.acceptanceRequired = false,
    this.acceptanceStatus = 'not_required',
    this.acceptedAt,
    this.verificationCode,
  });

  bool get isPaid => paymentStatus == 'paid';

  /// Effective delivery verification code (from order, attached ride or delivery payload).
  String? get activeVerificationCode {
    if (verificationCode != null && verificationCode!.trim().isNotEmpty) {
      return verificationCode!.trim();
    }
    final fromRide = ride?['verification_code'] ??
        ride?['delivery_code'] ??
        ride?['delivery_pin'] ??
        ride?['otp'];
    if (fromRide != null && fromRide.toString().trim().isNotEmpty) {
      return fromRide.toString().trim();
    }
    return null;
  }

  /// True when the merchant has explicitly accepted this order (pre-payment acceptance flow).
  bool get isAccepted => acceptanceStatus == 'accepted' || !acceptanceRequired;

  /// True when awaiting the merchant's accept/decline decision.
  bool get isPendingAcceptance => acceptanceRequired && acceptanceStatus == 'pending';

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

  /// A courier is attached and still live; a cancelled ride is not one.
  bool get hasActiveRide {
    if (rideId == null) return false;
    final status = ride?['status']?.toString();
    return status != 'cancelled' && status != 'canceled';
  }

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
      isOverdue: j['is_overdue'] == true,
      createdAt: j['created_at'] != null
          ? DateTime.tryParse(j['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
      confirmedAt: j['confirmed_at'] != null
          ? DateTime.tryParse(j['confirmed_at'].toString())
          : null,
      groupReference: j['group_reference']?.toString(),
      isGroupPrimary: j['is_group_primary'] != null
          ? parseLooseBool(j['is_group_primary'])
          : true,
      groupDeliveryFee: j['group_delivery_fee'] != null
          ? double.tryParse(j['group_delivery_fee'].toString())
          : null,
      requiresPrescription: parseLooseBool(j['requires_prescription']),
      prescriptionPhotoUrl: (j['prescription_photo_url'] ?? j['prescription_photo_path'])?.toString(),
      prescriptionStatus: j['prescription_status']?.toString() ?? 'none',
      pharmacistNotes: j['pharmacist_notes']?.toString(),
      paymentStatus: j['payment_status']?.toString() ?? 'pending',
      paymentMethod: j['payment_method_id']?.toString() ?? j['payment_method']?.toString(),
      paymentReference: j['payment_reference']?.toString(),
      authorizationUrl: j['authorization_url']?.toString(),
      paidAt: j['paid_at'] != null
          ? DateTime.tryParse(j['paid_at'].toString())
          : null,
      autoDeclineMinutes: j['auto_decline_minutes'] is num
          ? (j['auto_decline_minutes'] as num).toInt()
          : int.tryParse(j['auto_decline_minutes']?.toString() ?? ''),
      acceptanceRequired: parseLooseBool(j['acceptance_required']),
      acceptanceStatus: j['acceptance_status']?.toString() ?? 'not_required',
      acceptedAt: j['accepted_at'] != null
          ? DateTime.tryParse(j['accepted_at'].toString())
          : null,
      verificationCode: (j['verification_code'] ??
              j['delivery_code'] ??
              j['delivery_pin'] ??
              j['otp'] ??
              (j['ride'] is Map
                  ? (j['ride']['verification_code'] ??
                      j['ride']['delivery_code'] ??
                      j['ride']['delivery_pin'] ??
                      j['ride']['otp'])
                  : null) ??
              (j['delivery'] is Map
                  ? (j['delivery']['verification_code'] ??
                      j['delivery']['delivery_code'] ??
                      j['delivery']['delivery_pin'] ??
                      j['delivery']['otp'])
                  : null) ??
              (j['metadata'] is Map
                  ? (j['metadata']['verification_code'] ??
                      j['metadata']['delivery_code'])
                  : null))
          ?.toString(),
    );
  }
}

class MerchantOrderItem {
  final int id;
  final int? menuItemId;
  final int? variantId;
  final String name;
  final double price;
  final double? basePrice;
  final double? optionsTotal;
  final int quantity;
  final String? notes;
  final List<dynamic>? selectedOptions;
  final String? _optionsSummary;
  final Map<String, dynamic>? itemSnapshot;

  MerchantOrderItem({
    required this.id,
    this.menuItemId,
    this.variantId,
    required this.name,
    required this.price,
    this.basePrice,
    this.optionsTotal,
    required this.quantity,
    this.notes,
    this.selectedOptions,
    String? optionsSummary,
    Map<String, dynamic>? itemSnapshot,
    bool? requiresPrep,
    int? prepTimeMinutes,
  })  : _optionsSummary = optionsSummary,
        itemSnapshot = _buildItemSnapshot(itemSnapshot, requiresPrep, prepTimeMinutes);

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

  /// Formatted options summary, e.g. "S · Navy"
  String get optionsSummary {
    if (selectedOptions != null && selectedOptions!.isNotEmpty) {
      final names = <String>[];
      for (final opt in selectedOptions!) {
        if (opt is Map) {
          final n = opt['option_name'] ?? opt['name'];
          if (n != null && n.toString().isNotEmpty) {
            names.add(n.toString());
          }
        } else if (opt != null && opt.toString().isNotEmpty) {
          names.add(opt.toString());
        }
      }
      if (names.isNotEmpty) return names.join(' · ');
    }
    return _optionsSummary ?? '';
  }

  /// Whether this individual item requires preparation time.
  bool get requiresPrep => resolveRequiresPrep(itemSnapshot);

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

  factory MerchantOrderItem.fromJson(Map<String, dynamic> j) {
    List<dynamic>? parsedOptions;
    if (j['selected_options'] is List) {
      parsedOptions = j['selected_options'] as List;
    } else if (j['selected_options'] is String &&
        (j['selected_options'] as String).trim().startsWith('[')) {
      try {
        parsedOptions = jsonDecode(j['selected_options'] as String) as List?;
      } catch (_) {}
    }

    return MerchantOrderItem(
      id: j['id'] != null
          ? (j['id'] is int ? j['id'] : int.tryParse(j['id'].toString()) ?? 0)
          : (int.tryParse(j['menu_item_id']?.toString() ?? '0') ?? 0),
      menuItemId: j['menu_item_id'] != null ? int.tryParse(j['menu_item_id'].toString()) : null,
      variantId: j['variant_id'] != null ? int.tryParse(j['variant_id'].toString()) : null,
      name: j['name']?.toString() ?? '',
      price: double.tryParse(j['price']?.toString() ?? '0') ?? 0.0,
      basePrice: j['base_price'] != null ? double.tryParse(j['base_price'].toString()) : null,
      optionsTotal: j['options_total'] != null ? double.tryParse(j['options_total'].toString()) : null,
      quantity: j['quantity'] is int
          ? j['quantity']
          : (int.tryParse(j['quantity']?.toString() ?? '1') ?? 1),
      notes: j['notes']?.toString(),
      selectedOptions: parsedOptions,
      optionsSummary: j['options_summary']?.toString(),
      itemSnapshot: j['item_snapshot'] is Map
          ? Map<String, dynamic>.from(j['item_snapshot'])
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    if (menuItemId != null) 'menu_item_id': menuItemId,
    if (variantId != null) 'variant_id': variantId,
    'name': name,
    'price': price,
    if (basePrice != null) 'base_price': basePrice,
    if (optionsTotal != null) 'options_total': optionsTotal,
    'quantity': quantity,
    if (notes != null) 'notes': notes,
    if (selectedOptions != null) 'selected_options': selectedOptions,
    'options_summary': optionsSummary,
    if (itemSnapshot != null) 'item_snapshot': itemSnapshot,
  };
}
