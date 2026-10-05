class MerchantCategory {
  final int id;
  final String name;
  final int? sortOrder;
  final String? iconPath;
  final String? description;
  final int? merchantCount;

  const MerchantCategory({
    required this.id,
    required this.name,
    this.sortOrder,
    this.iconPath,
    this.description,
    this.merchantCount,
  });

  factory MerchantCategory.fromJson(Map<String, dynamic> json) {
    return MerchantCategory(
      id: json['id'] is int
          ? json['id'] as int
          : int.tryParse(json['id']?.toString() ?? '0') ?? 0,
      name: json['name']?.toString() ?? '',
      sortOrder: json['sort_order'] is int
          ? json['sort_order'] as int
          : int.tryParse(json['sort_order']?.toString() ?? ''),
      iconPath: json['icon_path']?.toString() ?? json['icon']?.toString(),
      description: json['description']?.toString(),
      merchantCount: json['merchants_count'] is int
          ? json['merchants_count'] as int
          : (json['merchant_count'] is int
              ? json['merchant_count'] as int
              : int.tryParse(json['merchants_count']?.toString() ??
                  json['merchant_count']?.toString() ??
                  '')),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (sortOrder != null) 'sort_order': sortOrder,
        if (iconPath != null) 'icon_path': iconPath,
        if (description != null) 'description': description,
        if (merchantCount != null) 'merchants_count': merchantCount,
      };

  MerchantCategory copyWith({
    int? id,
    String? name,
    int? sortOrder,
    String? iconPath,
    String? description,
    int? merchantCount,
  }) {
    return MerchantCategory(
      id: id ?? this.id,
      name: name ?? this.name,
      sortOrder: sortOrder ?? this.sortOrder,
      iconPath: iconPath ?? this.iconPath,
      description: description ?? this.description,
      merchantCount: merchantCount ?? this.merchantCount,
    );
  }
}
