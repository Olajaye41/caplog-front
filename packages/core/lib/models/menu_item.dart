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

  /// Whether this item requires kitchen/artisan prep time before pickup.
  /// When false, item is off-the-shelf, ready-to-go, or instant (e.g. groceries, drinks, retail).
  bool get requiresPrep {
    if (metadata != null) {
      if (metadata!.containsKey('requires_prep')) {
        final val = metadata!['requires_prep'];
        return val == true ||
            val?.toString() == '1' ||
            val?.toString() == 'true';
      }
      if (metadata!.containsKey('prep_time_minutes') ||
          metadata!.containsKey('prep_minutes')) {
        final pm = int.tryParse(
            (metadata!['prep_time_minutes'] ?? metadata!['prep_minutes'])
                    ?.toString() ??
                '');
        if (pm != null && pm == 0) return false;
      }
    }
    return true;
  }

  /// Estimated prep time for this item in minutes (0 if requiresPrep is false).
  int get prepTimeMinutes {
    if (!requiresPrep) return 0;
    final val = metadata?['prep_time_minutes'] ?? metadata?['prep_minutes'];
    if (val is int) return val;
    return int.tryParse(val?.toString() ?? '') ?? 0;
  }

  factory MenuItem.fromJson(Map<String, dynamic> j) => MenuItem(
    id: j['id'] is int ? j['id'] : (int.tryParse(j['id']?.toString() ?? '0') ?? 0),
    merchantId: j['merchant_id'] is int
        ? j['merchant_id']
        : (int.tryParse(j['merchant_id']?.toString() ?? '0') ?? 0),
    name: j['name']?.toString() ?? '',
    description: j['description']?.toString(),
    price: double.tryParse(j['price']?.toString() ?? '0') ?? 0.0,
    imageUrl: j['image_url']?.toString(),
    isAvailable: j['is_available'] == true || j['is_available'] == 1 || j['is_available'] == '1' || j['is_available'] == 'true',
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
      return map.isNotEmpty ? map : null;
    }(),
  );
}
