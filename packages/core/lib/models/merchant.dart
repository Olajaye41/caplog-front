class Merchant {
  final int id;
  final String businessName;
  final String? logoUrl;
  final String? bannerUrl;
  final String? description;
  final String address;
  final double lat, lng;
  final bool isOpen;
  final double? rating;
  final String categoryName;
  final int? estimatedMinutes;

  Merchant({
    required this.id,
    required this.businessName,
    this.logoUrl,
    this.bannerUrl,
    this.description,
    required this.address,
    required this.lat,
    required this.lng,
    required this.isOpen,
    this.rating,
    required this.categoryName,
    this.estimatedMinutes,
  });

  factory Merchant.fromJson(Map<String, dynamic> j) => Merchant(
    id: j['id'],
    businessName: j['business_name'],
    logoUrl: j['logo_url'],
    bannerUrl: j['banner_url'],
    description: j['description'],
    address: j['address'],
    lat: (j['lat'] as num).toDouble(),
    lng: (j['lng'] as num).toDouble(),
    isOpen: j['is_open'] == true,
    rating: j['rating'] != null ? (j['rating'] as num).toDouble() : null,
    categoryName: j['category_name'] ?? (j['category'] != null ? j['category']['name'] : ''),
    estimatedMinutes: j['estimated_minutes'],
  );
}
