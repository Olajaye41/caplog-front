import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:core/theme.dart';
import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/models.dart';
import 'package:core/utils/error_message.dart';
import 'package:core/utils/media_url.dart';

import '../api_config.dart';

enum _VendorFilter {
  all,
  openNow,
  topRated,
  fastDelivery,
}

class _CategoryItemData {
  final String key;
  final String name;
  final String subtitle;
  final IconData icon;
  final int count;
  final int? id;

  const _CategoryItemData({
    required this.key,
    required this.name,
    required this.subtitle,
    required this.icon,
    this.count = 0,
    this.id,
  });
}

class CategoriesScreen extends StatefulWidget {
  final ApiClient? apiClient;

  const CategoriesScreen({
    super.key,
    this.apiClient,
  });

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<_CategoryItemData> _categories = [];
  List<Merchant> _allMerchants = [];
  int? _selectedCategoryId;
  String _selectedCategoryName = '';
  _VendorFilter _activeFilter = _VendorFilter.all;

  bool _loading = true;
  String? _error;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() {
      if (!mounted) return;
      setState(() => _searchQuery = _searchCtrl.text.trim().toLowerCase());
    });
    _fetchData();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  static IconData _iconForCategory(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('all') || lower.contains('for you')) {
      return Icons.auto_awesome_rounded;
    }
    if (lower.contains('food') ||
        lower.contains('restaurant') ||
        lower.contains('eat') ||
        lower.contains('meal') ||
        lower.contains('dining') ||
        lower.contains('cafe')) {
      return Icons.restaurant_rounded;
    }
    if (lower.contains('groc') ||
        lower.contains('mart') ||
        lower.contains('market') ||
        lower.contains('supermarket') ||
        lower.contains('fresh')) {
      return Icons.local_grocery_store_rounded;
    }
    if (lower.contains('pharm') ||
        lower.contains('drug') ||
        lower.contains('med') ||
        lower.contains('clinic') ||
        lower.contains('health')) {
      return Icons.local_pharmacy_rounded;
    }
    if (lower.contains('bake') ||
        lower.contains('cake') ||
        lower.contains('pastry') ||
        lower.contains('bread') ||
        lower.contains('sweet')) {
      return Icons.bakery_dining_rounded;
    }
    if (lower.contains('drink') ||
        lower.contains('wine') ||
        lower.contains('bar') ||
        lower.contains('beverag') ||
        lower.contains('beer') ||
        lower.contains('liquor')) {
      return Icons.local_bar_rounded;
    }
    if (lower.contains('electr') ||
        lower.contains('phone') ||
        lower.contains('tech') ||
        lower.contains('gadget') ||
        lower.contains('device')) {
      return Icons.devices_other_rounded;
    }
    if (lower.contains('fashion') ||
        lower.contains('cloth') ||
        lower.contains('wear') ||
        lower.contains('apparel') ||
        lower.contains('shoe')) {
      return Icons.checkroom_rounded;
    }
    if (lower.contains('auto') ||
        lower.contains('car') ||
        lower.contains('vehicle')) {
      return Icons.directions_car_rounded;
    }
    if (lower.contains('beauty') ||
        lower.contains('spa') ||
        lower.contains('cosmetic')) {
      return Icons.spa_rounded;
    }
    if (lower.contains('home') ||
        lower.contains('decor') ||
        lower.contains('furnit')) {
      return Icons.weekend_rounded;
    }
    return Icons.storefront_rounded;
  }

  static List _extractMerchantsList(Map<String, dynamic> response) {
    final merchantsField = response['merchants'];
    if (merchantsField is List) return merchantsField;
    if (merchantsField is Map) {
      if (merchantsField['data'] is List) {
        return merchantsField['data'] as List;
      }
      return merchantsField.values.whereType<Map>().toList();
    }
    if (response['data'] is List) return response['data'] as List;
    return const [];
  }

  Future<void> _fetchData() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final token = context.read<AuthStore>().token;
      final api = widget.apiClient ?? ApiClient(baseUrl: apiBase, authToken: token);

      // 1. Detect user location dynamically (skip in test when apiClient is injected)
      double? lat;
      double? lng;
      if (widget.apiClient == null) {
        try {
          final serviceEnabled = await Geolocator.isLocationServiceEnabled().timeout(
            const Duration(seconds: 2),
            onTimeout: () => false,
          );
          if (serviceEnabled) {
            var permission = await Geolocator.checkPermission().timeout(
              const Duration(seconds: 2),
              onTimeout: () => LocationPermission.denied,
            );
            if (permission == LocationPermission.denied) {
              permission = await Geolocator.requestPermission().timeout(
                const Duration(seconds: 2),
                onTimeout: () => LocationPermission.denied,
              );
            }
            if (permission == LocationPermission.whileInUse ||
                permission == LocationPermission.always) {
              final position = await Geolocator.getCurrentPosition(
                locationSettings: const LocationSettings(
                  accuracy: LocationAccuracy.high,
                  timeLimit: Duration(seconds: 4),
                ),
              );
              lat = position.latitude;
              lng = position.longitude;
            }
          }
        } catch (e) {
          debugPrint('Location detection error in CategoriesScreen: $e');
        }
      }

      // 2. Fetch merchants from backend
      Map<String, dynamic> response = {};
      List rawList = [];

      // If coordinates detected, try location-filtered query first
      if (lat != null && lng != null) {
        try {
          response = await api.get('/merchants?lat=$lat&lng=$lng&radius_km=100');
          rawList = _extractMerchantsList(response);
        } catch (e) {
          debugPrint('Location-based merchants fetch failed: $e');
        }
      }

      // If no merchants found within radius (or location failed), fetch with expanded radius
      if (rawList.isEmpty) {
        try {
          final qLat = lat ?? 4.9589;
          final qLng = lng ?? 8.3269;
          final fallbackRes = await api.get('/merchants?lat=$qLat&lng=$qLng&radius_km=10000');
          final fallbackList = _extractMerchantsList(fallbackRes);
          if (fallbackList.isNotEmpty) {
            rawList = fallbackList;
            response = fallbackRes;
          }
        } catch (e) {
          debugPrint('Fallback merchants fetch failed: $e');
          if (response.isEmpty) rethrow;
        }
      }

      final loadedMerchants = rawList
          .whereType<Map>()
          .map((j) => Merchant.fromJson(Map<String, dynamic>.from(j)))
          .toList();

      // 3. Extract categories from backend response (prefer backend array for IDs).
      final List<({int? id, String name})> backendCats = [];

      if (response['categories'] is List) {
        for (final item in (response['categories'] as List)) {
          if (item is! Map) continue;
          final name = item['name']?.toString().trim() ?? '';
          if (name.isEmpty || name.toLowerCase() == 'null' || name.toLowerCase() == 'all') continue;
          final id = int.tryParse(item['id']?.toString() ?? '');
          if (!backendCats.any((c) => c.name.toLowerCase() == name.toLowerCase())) {
            backendCats.add((id: id, name: name));
          }
        }
      }

      // Fall back to merchant category names when backend doesn't send a categories array.
      if (backendCats.isEmpty) {
        for (final m in loadedMerchants) {
          final cat = m.categoryName.trim();
          if (cat.isEmpty || cat.toLowerCase() == 'null') continue;
          if (!backendCats.any((c) => c.name.toLowerCase() == cat.toLowerCase())) {
            backendCats.add((id: m.categoryId, name: cat));
          }
        }
      }

      // 4. Assemble categories list.
      final List<_CategoryItemData> assembled = backendCats.map((c) {
        final count = loadedMerchants
            .where((m) => _isMerchantInCategory(m, c.name, categoryId: c.id))
            .length;
        return _CategoryItemData(
          key: c.name.toLowerCase(),
          name: c.name,
          subtitle: count == 1 ? '1 store available' : '$count stores available',
          icon: _iconForCategory(c.name),
          count: count,
          id: c.id,
        );
      }).toList();

      if (!mounted) return;
      setState(() {
        _categories = assembled;
        _allMerchants = loadedMerchants;
        if (_categories.isNotEmpty &&
            !_categories.any((c) => c.id == _selectedCategoryId && c.id != null)) {
          _selectedCategoryId = _categories.first.id;
          _selectedCategoryName = _categories.first.name;
        }
        _loading = false;
      });
    } catch (e) {
      debugPrint('Error loading category data: $e');
      if (!mounted) return;
      setState(() {
        _error = userFacingError(e);
        _loading = false;
      });
    }
  }

  bool _isMerchantInCategory(Merchant merchant, String categoryName, {int? categoryId}) {
    // ID-based match is exact and preferred when merchant category IDs are available.
    if (categoryId != null && merchant.categoryIds.isNotEmpty) {
      return merchant.categoryIds.contains(categoryId);
    }

    final target = categoryName.trim().toLowerCase();
    if (target == 'all' || target == 'for you') return true;

    final cat = merchant.categoryName.trim().toLowerCase();
    if (cat.isEmpty) return false;

    if (cat == target) return true;
    if (cat.contains(target) || target.contains(cat)) return true;
    if (target.contains('pharm') && cat.contains('pharm')) return true;
    if (target.contains('groc') && cat.contains('groc')) return true;
    if (target.contains('food') && (cat.contains('food') || cat.contains('restaurant'))) return true;

    return false;
  }

  List<Merchant> _getFilteredMerchants() {
    // 1. Filter by category (prefer ID when available).
    var list = _allMerchants.where((m) {
      return _isMerchantInCategory(m, _selectedCategoryName, categoryId: _selectedCategoryId);
    }).toList();

    // 2. Filter by search query if present
    if (_searchQuery.isNotEmpty) {
      list = list.where((m) {
        final q = _searchQuery;
        return m.businessName.toLowerCase().contains(q) ||
            m.categoryName.toLowerCase().contains(q) ||
            (m.description?.toLowerCase().contains(q) ?? false) ||
            m.address.toLowerCase().contains(q);
      }).toList();
    }

    // 3. Filter by sub-filter chips
    switch (_activeFilter) {
      case _VendorFilter.openNow:
        list = list.where((m) => m.isOpen).toList();
        break;
      case _VendorFilter.topRated:
        list = list.where((m) => (m.rating ?? 0) >= 4.0).toList();
        list.sort((a, b) => (b.rating ?? 0).compareTo(a.rating ?? 0));
        break;
      case _VendorFilter.fastDelivery:
        list = list.where((m) => (m.estimatedMinutes ?? 999) <= 30).toList();
        list.sort((a, b) => (a.estimatedMinutes ?? 999).compareTo(b.estimatedMinutes ?? 999));
        break;
      case _VendorFilter.all:
        break;
    }

    return list;
  }

  void _onSelectCategory(_CategoryItemData cat) {
    HapticFeedback.selectionClick();
    setState(() {
      _selectedCategoryName = cat.name;
      _selectedCategoryId = cat.id;
    });
  }

  void _onTapVendor(Merchant vendor) {
    HapticFeedback.lightImpact();
    Navigator.pushNamed(
      context,
      '/store',
      arguments: {
        'id': vendor.id,
        'lat': vendor.lat,
        'lng': vendor.lng,
        'address': vendor.address,
        'merchant': vendor,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = Theme.of(context).colorScheme.surface;
    final screenWidth = MediaQuery.of(context).size.width;
    final isWide = screenWidth >= 720;
    final isDesktop = screenWidth >= 1100;
    final sidebarWidth = isWide ? 150.0 : 104.0;

    final currentCat = _categories.firstWhere(
      (c) => _selectedCategoryId != null
          ? c.id == _selectedCategoryId
          : c.name.toLowerCase() == _selectedCategoryName.toLowerCase(),
      orElse: () => _categories.isNotEmpty
          ? _categories.first
          : const _CategoryItemData(
              key: 'category',
              name: 'Categories',
              subtitle: '',
              icon: Icons.category_rounded,
            ),
    );

    final filteredVendors = _getFilteredMerchants();

    // Filter categories sidebar based on search query if searching
    final visibleCategories = _searchQuery.isEmpty
        ? _categories
        : _categories.where((c) {
            final q = _searchQuery;
            final catMatches = c.name.toLowerCase().contains(q) || c.subtitle.toLowerCase().contains(q);
            final hasVendorMatches = _allMerchants.any(
              (m) => _isMerchantInCategory(m, c.name) &&
                  (m.businessName.toLowerCase().contains(q) || m.categoryName.toLowerCase().contains(q)),
            );
            return catMatches || hasVendorMatches;
          }).toList();

    return Scaffold(
      backgroundColor: surfaceColor,
      body: SafeArea(
        child: Column(
          children: [
            // Top Bar: Search Bar & Actions
            _buildTopBar(context, isDark: isDark),

            // Main Content Area: Two-Column Split
            Expanded(
              child: _loading
                  ? _buildLoadingState(isDark: isDark, sidebarWidth: sidebarWidth)
                  : _error != null && _categories.isEmpty
                      ? _buildErrorState(isDark: isDark)
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // 1. Left Column: Categories Sidebar (from Backend)
                            _buildLeftSidebar(
                              categories: visibleCategories,
                              isDark: isDark,
                              width: sidebarWidth,
                            ),

                            // Vertical divider
                            Container(
                              width: 1,
                              color: isDark
                                  ? AppTheme.darkBorder
                                  : const Color(0xFFE2E8F0).withValues(alpha: 0.8),
                            ),

                            // 2. Right Column: In-Category Vendors & Filters
                            Expanded(
                              child: _buildRightVendorsPane(
                                currentCategory: currentCat,
                                vendors: filteredVendors,
                                isDark: isDark,
                                isDesktop: isDesktop,
                                isWide: isWide,
                              ),
                            ),
                          ],
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context, {required bool isDark}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkSurface : Colors.white,
        border: Border(
          bottom: BorderSide(
            color: isDark ? AppTheme.darkBorder : const Color(0xFFF1F5F9),
            width: 1,
          ),
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: Container(
            height: 44,
            decoration: BoxDecoration(
              color: isDark ? AppTheme.darkSurfaceVariant : const Color(0xFFF6F8FA),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: isDark ? AppTheme.darkBorder : const Color(0xFFE2E8F0),
                width: 1,
              ),
            ),
            child: Row(
              children: [
                const SizedBox(width: 12),
                Icon(
                  Icons.search_rounded,
                  size: 20,
                  color: isDark ? AppTheme.darkMuted : AppTheme.muted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      color: isDark ? AppTheme.darkText : AppTheme.text,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Search stores, groceries, meals...',
                      hintStyle: GoogleFonts.inter(
                        fontSize: 13,
                        color: isDark ? AppTheme.darkMuted : AppTheme.muted,
                      ),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                  ),
                ),
                if (_searchCtrl.text.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.cancel_rounded, size: 18),
                    color: AppTheme.muted,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    onPressed: () => _searchCtrl.clear(),
                  ),
                const SizedBox(width: 4),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLeftSidebar({
    required List<_CategoryItemData> categories,
    required bool isDark,
    required double width,
  }) {
    final bgColor = isDark ? AppTheme.darkSurfaceVariant : const Color(0xFFF7F8FA);

    return Container(
      width: width,
      color: bgColor,
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 6),
        itemCount: categories.length,
        itemBuilder: (context, index) {
          final item = categories[index];
          final isSelected = item.id != null
              ? item.id == _selectedCategoryId
              : item.name.toLowerCase() == _selectedCategoryName.toLowerCase();

          return _SidebarCategoryTile(
            item: item,
            isSelected: isSelected,
            isDark: isDark,
            onTap: () => _onSelectCategory(item),
          );
        },
      ),
    );
  }

  Widget _buildRightVendorsPane({
    required _CategoryItemData currentCategory,
    required List<Merchant> vendors,
    required bool isDark,
    required bool isDesktop,
    required bool isWide,
  }) {
    final paneBg = isDark ? AppTheme.darkSurface : Colors.white;

    return Container(
      color: paneBg,
      child: RefreshIndicator(
        onRefresh: _fetchData,
        color: AppTheme.primary,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          slivers: [
            // Category Header Banner
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  currentCategory.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.3,
                                    color: isDark ? AppTheme.darkText : AppTheme.text,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppTheme.primary.withValues(alpha: isDark ? 0.2 : 0.1),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '${vendors.length}',
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.primary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            currentCategory.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              color: isDark ? AppTheme.darkMuted : AppTheme.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // In-Category Filter Chips Row
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: Row(
                    children: [
                      _buildFilterChip(
                        label: 'All',
                        filter: _VendorFilter.all,
                        isDark: isDark,
                      ),
                      const SizedBox(width: 6),
                      _buildFilterChip(
                        label: '🟢 Open Now',
                        filter: _VendorFilter.openNow,
                        isDark: isDark,
                      ),
                      const SizedBox(width: 6),
                      _buildFilterChip(
                        label: '⭐ Top Rated',
                        filter: _VendorFilter.topRated,
                        isDark: isDark,
                      ),
                      const SizedBox(width: 6),
                      _buildFilterChip(
                        label: '⚡ Fast Delivery',
                        filter: _VendorFilter.fastDelivery,
                        isDark: isDark,
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Vendors Grid or Empty State
            if (vendors.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _buildEmptyVendorsState(
                  currentCategory: currentCategory,
                  isDark: isDark,
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 24),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: isDesktop ? 4 : (isWide ? 3 : 2),
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    childAspectRatio: 0.74,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final vendor = vendors[index];
                      return _VendorCard(
                        vendor: vendor,
                        isDark: isDark,
                        onTap: () => _onTapVendor(vendor),
                      );
                    },
                    childCount: vendors.length,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required _VendorFilter filter,
    required bool isDark,
  }) {
    final isSelected = _activeFilter == filter;

    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _activeFilter = filter);
      },
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected
              ? AppTheme.primary.withValues(alpha: isDark ? 0.25 : 0.12)
              : (isDark ? AppTheme.darkSurfaceVariant : const Color(0xFFF1F5F9)),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected
                ? AppTheme.primary
                : (isDark ? AppTheme.darkBorder : const Color(0xFFE2E8F0)),
            width: 1,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected
                ? AppTheme.primary
                : (isDark ? AppTheme.darkText : const Color(0xFF475569)),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyVendorsState({
    required _CategoryItemData currentCategory,
    required bool isDark,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: isDark ? AppTheme.darkSurfaceVariant : const Color(0xFFF1F5F9),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.storefront_outlined,
                size: 28,
                color: isDark ? AppTheme.darkMuted : AppTheme.muted,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'No stores found in "${currentCategory.name}"',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: isDark ? AppTheme.darkText : AppTheme.text,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _activeFilter != _VendorFilter.all
                  ? 'Try clearing the active filter.'
                  : 'Check back soon as new verified merchants join daily.',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 12,
                color: isDark ? AppTheme.darkMuted : AppTheme.muted,
              ),
            ),
            const SizedBox(height: 16),
            if (_searchCtrl.text.isNotEmpty)
              OutlinedButton(
                onPressed: () => _searchCtrl.clear(),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.primary,
                  side: const BorderSide(color: AppTheme.primary),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.rSm),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                ),
                child: const Text('Clear Search', style: TextStyle(fontSize: 12)),
              )
            else if (_activeFilter != _VendorFilter.all)
              OutlinedButton(
                onPressed: () => setState(() => _activeFilter = _VendorFilter.all),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.primary,
                  side: const BorderSide(color: AppTheme.primary),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.rSm),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                ),
                child: const Text('Reset Filter', style: TextStyle(fontSize: 12)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadingState({required bool isDark, required double sidebarWidth}) {
    return Row(
      children: [
        Container(
          width: sidebarWidth,
          color: isDark ? AppTheme.darkSurfaceVariant : const Color(0xFFF7F8FA),
          child: ListView.builder(
            itemCount: 8,
            padding: const EdgeInsets.symmetric(vertical: 10),
            itemBuilder: (_, __) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Container(
                height: 18,
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF2A3D2E) : const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: GridView.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 0.74,
              ),
              itemCount: 6,
              itemBuilder: (_, __) => Container(
                decoration: BoxDecoration(
                  color: isDark ? AppTheme.darkSurfaceVariant : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(AppTheme.rMd),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildErrorState({required bool isDark}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline_rounded, size: 40, color: AppTheme.error),
            const SizedBox(height: 12),
            Text(
              'Unable to load categories',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: isDark ? AppTheme.darkText : AppTheme.text,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _error ?? 'An unexpected error occurred.',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                color: isDark ? AppTheme.darkMuted : AppTheme.muted,
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _fetchData,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.rSm),
                ),
              ),
              child: const Text('Try Again'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Category item in the left sidebar
class _SidebarCategoryTile extends StatelessWidget {
  final _CategoryItemData item;
  final bool isSelected;
  final bool isDark;
  final VoidCallback onTap;

  const _SidebarCategoryTile({
    required this.item,
    required this.isSelected,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final activeBg = isDark ? AppTheme.darkSurface : Colors.white;
    final inactiveBg = Colors.transparent;

    return Material(
      color: isSelected ? activeBg : inactiveBg,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 3.5,
                height: isSelected ? 24 : 0,
                decoration: BoxDecoration(
                  color: isSelected ? AppTheme.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  item.name,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: isSelected
                        ? (isDark ? Colors.white : AppTheme.primary)
                        : (isDark ? AppTheme.darkMuted : const Color(0xFF64748B)),
                    letterSpacing: -0.2,
                    height: 1.25,
                  ),
                ),
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}

/// Vendor Card inside the right pane grid
class _VendorCard extends StatelessWidget {
  final Merchant vendor;
  final bool isDark;
  final VoidCallback onTap;

  const _VendorCard({
    required this.vendor,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cardBg = isDark ? AppTheme.darkSurfaceVariant : Colors.white;
    final borderColor = isDark ? AppTheme.darkBorder : const Color(0xFFE2E8F0);
    final imageUrl = resolveMediaUrl(vendor.bannerUrl ?? vendor.logoUrl);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.rMd),
        child: Ink(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(AppTheme.rMd),
            border: Border.all(color: borderColor, width: 1),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top: Store Image with Status & Rating Badge
              ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(AppTheme.rMd - 1),
                ),
                child: AspectRatio(
                  aspectRatio: 1.35,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (imageUrl != null && imageUrl.isNotEmpty)
                        CachedNetworkImage(
                          imageUrl: imageUrl,
                          fit: BoxFit.cover,
                          placeholder: (_, __) => Container(
                            color: isDark
                                ? const Color(0xFF2A3D2E)
                                : const Color(0xFFF1F5F9),
                            child: const Center(
                              child: Icon(
                                Icons.storefront_rounded,
                                size: 28,
                                color: AppTheme.muted,
                              ),
                            ),
                          ),
                          errorWidget: (_, __, ___) => _VendorImageFallback(
                            isOpen: vendor.isOpen,
                            isDark: isDark,
                          ),
                        )
                      else
                        _VendorImageFallback(
                          isOpen: vendor.isOpen,
                          isDark: isDark,
                        ),

                      // Status tag (OPEN / CLOSED)
                      Positioned(
                        top: 6,
                        right: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(
                            color: vendor.isOpen
                                ? const Color(0xFF048A33)
                                : const Color(0xFF64748B),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            vendor.isOpen ? 'OPEN' : 'CLOSED',
                            style: GoogleFonts.inter(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.2,
                            ),
                          ),
                        ),
                      ),

                      // Rating tag
                      if (vendor.rating != null && vendor.rating! > 0)
                        Positioned(
                          top: 6,
                          left: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.star_rounded, size: 10, color: Colors.amber),
                                const SizedBox(width: 2),
                                Text(
                                  vendor.rating!.toStringAsFixed(1),
                                  style: GoogleFonts.inter(
                                    color: Colors.white,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),

              // Bottom: Store Name, Category & ETA
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 7, 8, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            vendor.businessName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                              color: isDark ? AppTheme.darkText : AppTheme.text,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            vendor.categoryName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 10.5,
                              color: isDark ? AppTheme.darkMuted : AppTheme.muted,
                            ),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          const Icon(
                            Icons.bolt_rounded,
                            size: 13,
                            color: Color(0xFFF59E0B),
                          ),
                          const SizedBox(width: 2),
                          Text(
                            vendor.prepTimeDisplay,
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: isDark ? AppTheme.darkText : const Color(0xFF334155),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _VendorImageFallback extends StatelessWidget {
  final bool isOpen;
  final bool isDark;

  const _VendorImageFallback({
    required this.isOpen,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: isDark
          ? (isOpen ? AppTheme.primary.withValues(alpha: 0.15) : const Color(0xFF1E293B))
          : (isOpen ? AppTheme.primarySoft : const Color(0xFFF1F5F9)),
      child: Center(
        child: Icon(
          Icons.storefront_rounded,
          size: 32,
          color: isOpen ? AppTheme.primary : AppTheme.muted,
        ),
      ),
    );
  }
}
