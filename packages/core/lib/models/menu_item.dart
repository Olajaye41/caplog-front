class MenuItem {
  final int id;
  final int merchantId;
  final String name;
  final String? description;
  final double price;
  final String? imageUrl;
  final bool isAvailable;
  final String? category;

  MenuItem({
    required this.id,
    required this.merchantId,
    required this.name,
    this.description,
    required this.price,
    this.imageUrl,
    required this.isAvailable,
    this.category,
  });

  factory MenuItem.fromJson(Map<String, dynamic> j) => MenuItem(
    id: j['id'],
    merchantId: j['merchant_id'],
    name: j['name'],
    description: j['description'],
    price: (j['price'] as num).toDouble(),
    imageUrl: j['image_url'],
    isAvailable: j['is_available'] == true,
    category: j['category'],
  );
}
