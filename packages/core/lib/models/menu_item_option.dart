class MenuItemOption {
  final int id;
  final String name;
  final double priceDelta;
  final String? swatchHex;
  final String? imageUrl;
  final bool isAvailable;
  final bool isDefault;
  final int sortOrder;

  MenuItemOption({
    required this.id,
    required this.name,
    this.priceDelta = 0.0,
    this.swatchHex,
    this.imageUrl,
    this.isAvailable = true,
    this.isDefault = false,
    this.sortOrder = 0,
  });

  factory MenuItemOption.fromJson(Map<String, dynamic> j) {
    return MenuItemOption(
      id: j['id'] is int ? j['id'] : (int.tryParse(j['id']?.toString() ?? '0') ?? 0),
      name: j['name']?.toString() ?? '',
      priceDelta: double.tryParse(j['price_delta']?.toString() ?? '0') ?? 0.0,
      swatchHex: j['swatch_hex']?.toString(),
      imageUrl: j['image_url']?.toString(),
      isAvailable: j['is_available'] == null ? true : (j['is_available'] == true || j['is_available'] == 1 || j['is_available'] == '1' || j['is_available'] == 'true'),
      isDefault: j['is_default'] == true || j['is_default'] == 1 || j['is_default'] == '1' || j['is_default'] == 'true',
      sortOrder: j['sort_order'] is int ? j['sort_order'] : (int.tryParse(j['sort_order']?.toString() ?? '0') ?? 0),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'price_delta': priceDelta,
    'swatch_hex': swatchHex,
    'image_url': imageUrl,
    'is_available': isAvailable,
    'is_default': isDefault,
    'sort_order': sortOrder,
  };
}

class MenuItemOptionGroup {
  final int id;
  final String? templateKey;
  final String name;
  final String displayType; // chips, swatch, list
  final int minSelect;
  final int maxSelect;
  final bool isVariantAxis;
  final int sortOrder;
  final List<MenuItemOption> options;

  bool get isRequired => minSelect > 0;
  bool get isSingleSelect => minSelect == 1 && maxSelect == 1;

  MenuItemOptionGroup({
    required this.id,
    this.templateKey,
    required this.name,
    this.displayType = 'chips',
    this.minSelect = 0,
    this.maxSelect = 1,
    this.isVariantAxis = false,
    this.sortOrder = 0,
    this.options = const [],
  });

  factory MenuItemOptionGroup.fromJson(Map<String, dynamic> j) {
    final rawOptions = j['options'];
    final optionsList = <MenuItemOption>[];
    if (rawOptions is List) {
      for (final opt in rawOptions) {
        if (opt is Map) {
          optionsList.add(MenuItemOption.fromJson(Map<String, dynamic>.from(opt)));
        }
      }
    }

    return MenuItemOptionGroup(
      id: j['id'] is int ? j['id'] : (int.tryParse(j['id']?.toString() ?? '0') ?? 0),
      templateKey: j['template_key']?.toString(),
      name: j['name']?.toString() ?? '',
      displayType: j['display_type']?.toString() ?? 'chips',
      minSelect: j['min_select'] is int ? j['min_select'] : (int.tryParse(j['min_select']?.toString() ?? '0') ?? 0),
      maxSelect: j['max_select'] is int ? j['max_select'] : (int.tryParse(j['max_select']?.toString() ?? '1') ?? 1),
      isVariantAxis: j['is_variant_axis'] == true || j['is_variant_axis'] == 1 || j['is_variant_axis'] == '1' || j['is_variant_axis'] == 'true',
      sortOrder: j['sort_order'] is int ? j['sort_order'] : (int.tryParse(j['sort_order']?.toString() ?? '0') ?? 0),
      options: optionsList,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'template_key': templateKey,
    'name': name,
    'display_type': displayType,
    'min_select': minSelect,
    'max_select': maxSelect,
    'is_variant_axis': isVariantAxis,
    'sort_order': sortOrder,
    'options': options.map((o) => o.toJson()).toList(),
  };
}

class MenuItemVariant {
  final int id;
  final List<int> optionIds;
  final String? sku;
  final double? priceOverride;
  final double? price;
  final int? stockQuantity;
  final bool isAvailable;
  final bool lowStock;
  final int? stockLeft;

  MenuItemVariant({
    required this.id,
    required this.optionIds,
    this.sku,
    this.priceOverride,
    this.price,
    this.stockQuantity,
    this.isAvailable = true,
    this.lowStock = false,
    this.stockLeft,
  });

  bool get isSellable => isAvailable && (stockQuantity == null || stockQuantity! > 0);

  factory MenuItemVariant.fromJson(Map<String, dynamic> j) {
    final rawIds = j['option_ids'];
    final idList = <int>[];
    if (rawIds is List) {
      for (final id in rawIds) {
        if (id is int) {
          idList.add(id);
        } else {
          final parsed = int.tryParse(id?.toString() ?? '');
          if (parsed != null) idList.add(parsed);
        }
      }
    }
    idList.sort();

    return MenuItemVariant(
      id: j['id'] is int ? j['id'] : (int.tryParse(j['id']?.toString() ?? '0') ?? 0),
      optionIds: idList,
      sku: j['sku']?.toString(),
      priceOverride: j['price_override'] != null ? double.tryParse(j['price_override'].toString()) : null,
      price: j['price'] != null ? double.tryParse(j['price'].toString()) : null,
      stockQuantity: j['stock_quantity'] != null ? int.tryParse(j['stock_quantity'].toString()) : null,
      isAvailable: j['is_available'] == null ? true : (j['is_available'] == true || j['is_available'] == 1 || j['is_available'] == '1' || j['is_available'] == 'true'),
      lowStock: j['low_stock'] == true || j['low_stock'] == 1 || j['low_stock'] == '1' || j['low_stock'] == 'true',
      stockLeft: j['stock_left'] != null ? int.tryParse(j['stock_left'].toString()) : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'option_ids': optionIds,
    'sku': sku,
    'price_override': priceOverride,
    'price': price,
    'stock_quantity': stockQuantity,
    'is_available': isAvailable,
    'low_stock': lowStock,
    'stock_left': stockLeft,
  };
}
