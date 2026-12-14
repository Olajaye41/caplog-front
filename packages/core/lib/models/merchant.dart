import '../utils/bool_parse.dart';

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
  final String? opensAt;
  final String? closesAt;
  final int? reviewCount;
  final int? categoryId;
  /// All category IDs this merchant belongs to (including primary).
  final List<int> categoryIds;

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
    this.opensAt,
    this.closesAt,
    this.reviewCount,
    this.categoryId,
    this.categoryIds = const [],
  });

  /// Whether this vendor requires preparation time (e.g. restaurant/bakeries).
  /// False for instant fulfillment (e.g. supermarkets, groceries, pharmacies, retail).
  bool get requiresPrep => (estimatedMinutes ?? 1) > 0;

  /// User-facing display string for vendor preparation time.
  String get prepTimeDisplay =>
      estimatedMinutes == 0 ? 'Instant' : '${estimatedMinutes ?? 25} min';

  factory Merchant.fromJson(Map<String, dynamic> j) => Merchant(
    id: j['id'] is int ? j['id'] : (int.tryParse(j['id']?.toString() ?? '0') ?? 0),
    businessName: j['business_name']?.toString() ?? '',
    logoUrl: j['logo_url']?.toString(),
    bannerUrl: j['banner_url']?.toString(),
    description: j['description']?.toString(),
    address: j['address']?.toString() ?? '',
    lat: (j['lat'] as num?)?.toDouble() ?? 0.0,
    lng: (j['lng'] as num?)?.toDouble() ?? 0.0,
    isOpen: parseLooseBool(j['is_open']),
    rating: j['rating'] != null ? (j['rating'] as num?)?.toDouble() : null,
    categoryName: j['category_name']?.toString() ??
        (j['category'] is Map ? j['category']['name']?.toString() ?? '' : ''),
    estimatedMinutes: j['estimated_minutes'] is int
        ? j['estimated_minutes']
        : int.tryParse(j['estimated_minutes']?.toString() ?? ''),
    opensAt: j['opens_at']?.toString(),
    closesAt: j['closes_at']?.toString(),
    reviewCount: j['review_count'] is int
        ? j['review_count']
        : int.tryParse(j['review_count']?.toString() ?? ''),
    categoryId: j['business_category_id'] is int
        ? j['business_category_id']
        : int.tryParse(j['business_category_id']?.toString() ??
            j['category_id']?.toString() ??
            (j['category'] is Map ? j['category']['id']?.toString() ?? '' : '')),
    categoryIds: () {
      final primary = j['business_category_id'] is int
          ? j['business_category_id'] as int
          : int.tryParse(j['business_category_id']?.toString() ??
              j['category_id']?.toString() ??
              (j['category'] is Map ? j['category']['id']?.toString() ?? '' : ''));
      final rawCats = j['categories'];
      if (rawCats is List) {
        final ids = rawCats
            .whereType<Map>()
            .map((c) => int.tryParse(c['id']?.toString() ?? ''))
            .whereType<int>()
            .toList();
        if (ids.isNotEmpty) return ids;
      }
      return primary != null ? [primary] : <int>[];
    }(),
  );
}
