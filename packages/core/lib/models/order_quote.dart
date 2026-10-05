class QuoteSelectedOption {
  final int groupId;
  final String groupName;
  final int optionId;
  final String optionName;
  final double priceDelta;

  QuoteSelectedOption({
    required this.groupId,
    required this.groupName,
    required this.optionId,
    required this.optionName,
    this.priceDelta = 0.0,
  });

  factory QuoteSelectedOption.fromJson(Map<String, dynamic> j) => QuoteSelectedOption(
    groupId: j['group_id'] is int ? j['group_id'] : (int.tryParse(j['group_id']?.toString() ?? '0') ?? 0),
    groupName: j['group_name']?.toString() ?? '',
    optionId: j['option_id'] is int ? j['option_id'] : (int.tryParse(j['option_id']?.toString() ?? '0') ?? 0),
    optionName: j['option_name']?.toString() ?? '',
    priceDelta: double.tryParse(j['price_delta']?.toString() ?? '0') ?? 0.0,
  );

  Map<String, dynamic> toJson() => {
    'group_id': groupId,
    'group_name': groupName,
    'option_id': optionId,
    'option_name': optionName,
    'price_delta': priceDelta,
  };
}

class QuoteLine {
  final int index;
  final int menuItemId;
  final int merchantId;
  final String name;
  final int quantity;
  final double unitPrice;
  final double lineTotal;
  final int? variantId;
  final List<QuoteSelectedOption> selectedOptions;
  final List<String> errors;
  final List<String> warnings;

  bool get hasErrors => errors.isNotEmpty;
  bool get hasWarnings => warnings.isNotEmpty;

  QuoteLine({
    required this.index,
    required this.menuItemId,
    required this.merchantId,
    required this.name,
    required this.quantity,
    required this.unitPrice,
    required this.lineTotal,
    this.variantId,
    this.selectedOptions = const [],
    this.errors = const [],
    this.warnings = const [],
  });

  factory QuoteLine.fromJson(Map<String, dynamic> j) {
    final rawOptions = j['selected_options'];
    final optionsList = <QuoteSelectedOption>[];
    if (rawOptions is List) {
      for (final opt in rawOptions) {
        if (opt is Map) {
          optionsList.add(QuoteSelectedOption.fromJson(Map<String, dynamic>.from(opt)));
        }
      }
    }

    final rawErrors = j['errors'];
    final errorsList = <String>[];
    if (rawErrors is List) {
      for (final err in rawErrors) {
        if (err != null) errorsList.add(err.toString());
      }
    }

    final rawWarnings = j['warnings'];
    final warningsList = <String>[];
    if (rawWarnings is List) {
      for (final w in rawWarnings) {
        if (w != null) warningsList.add(w.toString());
      }
    }

    return QuoteLine(
      index: j['index'] is int ? j['index'] : (int.tryParse(j['index']?.toString() ?? '0') ?? 0),
      menuItemId: j['menu_item_id'] is int ? j['menu_item_id'] : (int.tryParse(j['menu_item_id']?.toString() ?? '0') ?? 0),
      merchantId: j['merchant_id'] is int ? j['merchant_id'] : (int.tryParse(j['merchant_id']?.toString() ?? '0') ?? 0),
      name: j['name']?.toString() ?? '',
      quantity: j['quantity'] is int ? j['quantity'] : (int.tryParse(j['quantity']?.toString() ?? '1') ?? 1),
      unitPrice: double.tryParse(j['unit_price']?.toString() ?? '0') ?? 0.0,
      lineTotal: double.tryParse(j['line_total']?.toString() ?? '0') ?? 0.0,
      variantId: j['variant_id'] != null ? int.tryParse(j['variant_id'].toString()) : null,
      selectedOptions: optionsList,
      errors: errorsList,
      warnings: warningsList,
    );
  }

  Map<String, dynamic> toJson() => {
    'index': index,
    'menu_item_id': menuItemId,
    'merchant_id': merchantId,
    'name': name,
    'quantity': quantity,
    'unit_price': unitPrice,
    'line_total': lineTotal,
    'variant_id': variantId,
    'selected_options': selectedOptions.map((o) => o.toJson()).toList(),
    'errors': errors,
    'warnings': warnings,
  };
}

class QuoteVendor {
  final int merchantId;
  final String name;
  final bool isOpen;
  final double subtotal;

  QuoteVendor({
    required this.merchantId,
    required this.name,
    required this.isOpen,
    required this.subtotal,
  });

  factory QuoteVendor.fromJson(Map<String, dynamic> j) => QuoteVendor(
    merchantId: j['merchant_id'] is int ? j['merchant_id'] : (int.tryParse(j['merchant_id']?.toString() ?? '0') ?? 0),
    name: j['name']?.toString() ?? '',
    isOpen: j['is_open'] == null ? true : (j['is_open'] == true || j['is_open'] == 1 || j['is_open'] == '1' || j['is_open'] == 'true'),
    subtotal: double.tryParse(j['subtotal']?.toString() ?? '0') ?? 0.0,
  );

  Map<String, dynamic> toJson() => {
    'merchant_id': merchantId,
    'name': name,
    'is_open': isOpen,
    'subtotal': subtotal,
  };
}

class QuoteDelivery {
  final bool available;
  final double instantFee;
  final double sharedFee;
  final String selectedType;
  final double deliveryFee;

  QuoteDelivery({
    required this.available,
    this.instantFee = 0.0,
    this.sharedFee = 0.0,
    this.selectedType = 'instant',
    this.deliveryFee = 0.0,
  });

  factory QuoteDelivery.fromJson(Map<String, dynamic> j) => QuoteDelivery(
    available: j['available'] == true || j['available'] == 1 || j['available'] == '1' || j['available'] == 'true',
    instantFee: double.tryParse(j['instant_fee']?.toString() ?? '0') ?? 0.0,
    sharedFee: double.tryParse(j['shared_fee']?.toString() ?? '0') ?? 0.0,
    selectedType: j['selected_type']?.toString() ?? 'instant',
    deliveryFee: double.tryParse(j['delivery_fee']?.toString() ?? '0') ?? 0.0,
  );

  Map<String, dynamic> toJson() => {
    'available': available,
    'instant_fee': instantFee,
    'shared_fee': sharedFee,
    'selected_type': selectedType,
    'delivery_fee': deliveryFee,
  };
}

class OrderQuote {
  final List<QuoteLine> lines;
  final List<QuoteVendor> vendors;
  final QuoteDelivery delivery;
  final double subtotal;
  final double total;
  final bool requiresPrescription;
  final bool canPlaceOrder;

  OrderQuote({
    this.lines = const [],
    this.vendors = const [],
    required this.delivery,
    this.subtotal = 0.0,
    this.total = 0.0,
    this.requiresPrescription = false,
    this.canPlaceOrder = true,
  });

  factory OrderQuote.fromJson(Map<String, dynamic> j) {
    final rawLines = j['lines'];
    final linesList = <QuoteLine>[];
    if (rawLines is List) {
      for (final l in rawLines) {
        if (l is Map) {
          linesList.add(QuoteLine.fromJson(Map<String, dynamic>.from(l)));
        }
      }
    }

    final rawVendors = j['vendors'];
    final vendorsList = <QuoteVendor>[];
    if (rawVendors is List) {
      for (final v in rawVendors) {
        if (v is Map) {
          vendorsList.add(QuoteVendor.fromJson(Map<String, dynamic>.from(v)));
        }
      }
    }

    final rawDelivery = j['delivery'] is Map ? Map<String, dynamic>.from(j['delivery']) : <String, dynamic>{};

    return OrderQuote(
      lines: linesList,
      vendors: vendorsList,
      delivery: QuoteDelivery.fromJson(rawDelivery),
      subtotal: double.tryParse(j['subtotal']?.toString() ?? '0') ?? 0.0,
      total: double.tryParse(j['total']?.toString() ?? '0') ?? 0.0,
      requiresPrescription: j['requires_prescription'] == true || j['requires_prescription'] == 1 || j['requires_prescription'] == '1' || j['requires_prescription'] == 'true',
      canPlaceOrder: j['can_place_order'] == true || j['can_place_order'] == 1 || j['can_place_order'] == '1' || j['can_place_order'] == 'true',
    );
  }

  Map<String, dynamic> toJson() => {
    'lines': lines.map((l) => l.toJson()).toList(),
    'vendors': vendors.map((v) => v.toJson()).toList(),
    'delivery': delivery.toJson(),
    'subtotal': subtotal,
    'total': total,
    'requires_prescription': requiresPrescription,
    'can_place_order': canPlaceOrder,
  };
}
