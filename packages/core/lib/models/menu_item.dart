import '../utils/bool_parse.dart';
import 'menu_item_option.dart';

class MenuItem {
  final int id;
  final int merchantId;
  final String name;
  final String? description;
  final double price;
  final String? imageUrl;
  final bool isAvailable;
  final String? category;
  final Map<String, dynamic>? metadata;
  final String? merchantName;
  final String? merchantCategory;
  final bool hasOptions;
  final bool hasRequiredOptions;
  final double? fromPrice;
  final bool trackStock;
  final bool lowStock;
  final int? stockLeft;
  final bool needsAttention;
  final List<String> needsAttentionReasons;

  /// Raw stock count. Only the merchant's own menu payload carries it; the public API hides it.
  final int? stockQuantity;

  /// The explicit merchant category this item belongs to (overrides the merchant's primary).
  final int? merchantCategoryId;
  final List<MenuItemOptionGroup> optionGroups;
  final List<MenuItemVariant> variants;

  MenuItem({
    required this.id,
    required this.merchantId,
    required this.name,
    this.description,
    required this.price,
    this.imageUrl,
    required this.isAvailable,
    this.category,
    Map<String, dynamic>? metadata,
    this.merchantName,
    this.merchantCategory,
    bool? requiresPrep,
    int? prepTimeMinutes,
    this.hasOptions = false,
    this.hasRequiredOptions = false,
    this.fromPrice,
    this.trackStock = false,
    this.lowStock = false,
    this.stockLeft,
    this.needsAttention = false,
    this.needsAttentionReasons = const [],
    this.stockQuantity,
    this.merchantCategoryId,
    this.optionGroups = const [],
    this.variants = const [],
  }) : metadata = _buildMetadata(metadata, requiresPrep, prepTimeMinutes);

  static Map<String, dynamic>? _buildMetadata(
    Map<String, dynamic>? metadata,
    bool? requiresPrep,
    int? prepTimeMinutes,
  ) {
    if (requiresPrep == null && prepTimeMinutes == null) return metadata;
    final map = Map<String, dynamic>.from(metadata ?? {});
    if (requiresPrep != null) map['requires_prep'] = requiresPrep;
    if (prepTimeMinutes != null) map['prep_time_minutes'] = prepTimeMinutes;
    return map;
  }

  bool get requiresPrescription =>
      metadata?['requires_prescription'] == true ||
      metadata?['requires_prescription']?.toString() == '1' ||
      metadata?['requires_prescription']?.toString() == 'true';

  /// Whether this item overrides the merchant's acceptance mode to always require explicit acceptance.
  /// null means inherit the merchant's setting; stored in metadata as requires_acceptance.
  bool? get requiresAcceptance {
    final v = metadata?['requires_acceptance'];
    if (v == null) return null;
    if (v == true || v.toString() == '1' || v.toString() == 'true') return true;
    if (v == false || v.toString() == '0' || v.toString() == 'false') return false;
    return null;
  }

  /// Whether this item requires kitchen/artisan prep time before pickup.
  /// When false, item is off-the-shelf, ready-to-go, or instant (e.g. groceries, drinks, retail).
  bool get requiresPrep => resolveRequiresPrep(metadata);

  /// Estimated prep time for this item in minutes (0 if requiresPrep is false).
  int get prepTimeMinutes {
    if (!requiresPrep) return 0;
    final val = metadata?['prep_time_minutes'] ?? metadata?['prep_minutes'];
    if (val is int) return val;
    return int.tryParse(val?.toString() ?? '') ?? 0;
  }

  MenuItem copyWith({
    int? id,
    int? merchantId,
    String? name,
    String? description,
    double? price,
    String? imageUrl,
    bool? isAvailable,
    String? category,
    Map<String, dynamic>? metadata,
    String? merchantName,
    String? merchantCategory,
    bool? hasOptions,
    bool? hasRequiredOptions,
    double? fromPrice,
    bool? trackStock,
    bool? lowStock,
    int? stockLeft,
    bool? needsAttention,
    List<String>? needsAttentionReasons,
    int? stockQuantity,
    int? merchantCategoryId,
    List<MenuItemOptionGroup>? optionGroups,
    List<MenuItemVariant>? variants,
  }) {
    return MenuItem(
      id: id ?? this.id,
      merchantId: merchantId ?? this.merchantId,
      name: name ?? this.name,
      description: description ?? this.description,
      price: price ?? this.price,
      imageUrl: imageUrl ?? this.imageUrl,
      isAvailable: isAvailable ?? this.isAvailable,
      category: category ?? this.category,
      metadata: metadata ?? this.metadata,
      merchantName: merchantName ?? this.merchantName,
      merchantCategory: merchantCategory ?? this.merchantCategory,
      hasOptions: hasOptions ?? this.hasOptions,
      hasRequiredOptions: hasRequiredOptions ?? this.hasRequiredOptions,
      fromPrice: fromPrice ?? this.fromPrice,
      trackStock: trackStock ?? this.trackStock,
      lowStock: lowStock ?? this.lowStock,
      stockLeft: stockLeft ?? this.stockLeft,
      needsAttention: needsAttention ?? this.needsAttention,
      needsAttentionReasons: needsAttentionReasons ?? this.needsAttentionReasons,
      stockQuantity: stockQuantity ?? this.stockQuantity,
      merchantCategoryId: merchantCategoryId ?? this.merchantCategoryId,
      optionGroups: optionGroups ?? this.optionGroups,
      variants: variants ?? this.variants,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'merchant_id': merchantId,
    'name': name,
    if (description != null) 'description': description,
    'price': price,
    if (imageUrl != null) 'image_url': imageUrl,
    'is_available': isAvailable,
    if (category != null) 'category': category,
    if (metadata != null) 'metadata': metadata,
    if (merchantName != null) 'merchant_name': merchantName,
    if (merchantCategory != null) 'merchant_category': merchantCategory,
    'has_options': hasOptions,
    'has_required_options': hasRequiredOptions,
    if (fromPrice != null) 'from_price': fromPrice,
    'track_stock': trackStock,
    'low_stock': lowStock,
    if (stockLeft != null) 'stock_left': stockLeft,
    'needs_attention': needsAttention,
    if (needsAttentionReasons.isNotEmpty) 'needs_attention_reasons': needsAttentionReasons,
    if (stockQuantity != null) 'stock_quantity': stockQuantity,
    if (merchantCategoryId != null) 'merchant_category_id': merchantCategoryId,
    'option_groups': optionGroups.map((g) => g.toJson()).toList(),
    'variants': variants.map((v) => v.toJson()).toList(),
  };

  factory MenuItem.fromJson(Map<String, dynamic> j) {
    final rawGroups = j['option_groups'];
    final groupsList = <MenuItemOptionGroup>[];
    if (rawGroups is List) {
      for (final g in rawGroups) {
        if (g is Map) {
          groupsList.add(MenuItemOptionGroup.fromJson(Map<String, dynamic>.from(g)));
        }
      }
    }

    final rawVariants = j['variants'];
    final variantsList = <MenuItemVariant>[];
    if (rawVariants is List) {
      for (final v in rawVariants) {
        if (v is Map) {
          variantsList.add(MenuItemVariant.fromJson(Map<String, dynamic>.from(v)));
        }
      }
    }

    final hasOpt = parseLooseBool(j['has_options']) || groupsList.isNotEmpty;

    final hasReqOpt = parseLooseBool(j['has_required_options']) ||
        groupsList.any((g) => g.isRequired);

    return MenuItem(
      id: j['id'] is int ? j['id'] : (int.tryParse(j['id']?.toString() ?? '0') ?? 0),
      merchantId: j['merchant_id'] is int
          ? j['merchant_id']
          : (int.tryParse(j['merchant_id']?.toString() ?? '0') ?? 0),
      name: j['name']?.toString() ?? '',
      description: j['description']?.toString(),
      price: double.tryParse(j['price']?.toString() ?? '0') ?? 0.0,
      imageUrl: j['image_url']?.toString(),
      isAvailable: parseLooseBool(j['is_available']),
      category: j['category']?.toString(),
      merchantName: j['merchant_name']?.toString() ??
          (j['merchant'] is Map
              ? j['merchant']['business_name']?.toString()
              : null),
      merchantCategory: j['merchant_category']?.toString() ??
          (j['merchant'] is Map && j['merchant']['category'] is Map
              ? j['merchant']['category']['name']?.toString()
              : (j['merchant'] is Map
                  ? j['merchant']['category_name']?.toString()
                  : null)),
      hasOptions: hasOpt,
      hasRequiredOptions: hasReqOpt,
      fromPrice: j['from_price'] != null ? double.tryParse(j['from_price'].toString()) : null,
      trackStock: parseLooseBool(j['track_stock']),
      lowStock: parseLooseBool(j['low_stock']),
      stockLeft: j['stock_left'] != null ? int.tryParse(j['stock_left'].toString()) : null,
      needsAttention: parseLooseBool(j['needs_attention']),
      needsAttentionReasons: j['needs_attention_reasons'] is List
          ? (j['needs_attention_reasons'] as List).map((e) => e.toString()).toList()
          : const [],
      stockQuantity:
          j['stock_quantity'] != null ? int.tryParse(j['stock_quantity'].toString()) : null,
      merchantCategoryId:
          j['merchant_category_id'] != null ? int.tryParse(j['merchant_category_id'].toString()) : null,
      optionGroups: groupsList,
      variants: variantsList,
      metadata: () {
        if (j['metadata'] is Map) {
          final map = Map<String, dynamic>.from(j['metadata']);
          if (!map.containsKey('requires_prescription') &&
              j['requires_prescription'] != null) {
            map['requires_prescription'] = j['requires_prescription'];
          }
          if (!map.containsKey('requires_prep') && j['requires_prep'] != null) {
            map['requires_prep'] = j['requires_prep'];
          }
          if (!map.containsKey('prep_time_minutes') &&
              (j['prep_time_minutes'] != null || j['prep_minutes'] != null)) {
            map['prep_time_minutes'] =
                j['prep_time_minutes'] ?? j['prep_minutes'];
          }
          // The dedicated column is what checkout enforces, so it wins over the
          // (possibly stale) copy kept inside metadata.
          if (j.containsKey('requires_acceptance')) {
            if (j['requires_acceptance'] != null) {
              map['requires_acceptance'] = j['requires_acceptance'];
            } else {
              map.remove('requires_acceptance');
            }
          }
          return map;
        }
        final map = <String, dynamic>{};
        if (j['requires_prescription'] != null) {
          map['requires_prescription'] = j['requires_prescription'];
        }
        if (j['requires_prep'] != null) {
          map['requires_prep'] = j['requires_prep'];
        }
        if (j['prep_time_minutes'] != null || j['prep_minutes'] != null) {
          map['prep_time_minutes'] =
              j['prep_time_minutes'] ?? j['prep_minutes'];
        }
        if (j['requires_acceptance'] != null) {
          map['requires_acceptance'] = j['requires_acceptance'];
        }
        return map.isNotEmpty ? map : null;
      }(),
    );
  }
}
