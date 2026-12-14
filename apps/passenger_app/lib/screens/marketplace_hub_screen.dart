import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:geolocator/geolocator.dart';
import 'package:cached_network_image/cached_network_image.dart';

import 'package:core/api_client.dart';
import 'package:core/models/merchant.dart';
import 'package:core/models/merchant_order.dart';
import 'package:core/models/menu_item.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/marketplace_widgets.dart';
import 'package:core/utils/error_message.dart';
import 'package:core/utils/money.dart';
import 'package:core/auth_store.dart';

import '../api_config.dart';
import '../providers/order_state_notifier.dart';
import '../providers/cart_notifier.dart';
import '../widgets/item_details_sheet.dart';

enum MarketplaceSort { nearest, topRated, fastest }

class MarketplaceHubScreen extends StatefulWidget {
  final ApiClient? apiClient;
  final bool embeddedMode;
  final double? initialLat;
  final double? initialLng;

  const MarketplaceHubScreen({
    super.key,
    this.embeddedMode = false,
    this.apiClient,
    this.initialLat,
    this.initialLng,
  });

  @override
  State<MarketplaceHubScreen> createState() => _MarketplaceHubScreenState();
}

class _MarketplaceHubScreenState extends State<MarketplaceHubScreen> {
  List<Merchant> _merchants = [];
  List<MenuItem> _trendingItems = [];
  bool _loading = true;
  String? _error;
  double _lat = 6.5244;
  double _lng = 3.3792;
  String _selectedCategory = 'All';
  int? _selectedCategoryId;
  List<String> _categories = ['All'];
  final Map<String, int> _categoryIdByName = {};
  MarketplaceSort _sortBy = MarketplaceSort.nearest;
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';

  bool _initializedFromArgs = false;

  Map<int, Merchant> get _merchantMap => {for (var m in _merchants) m.id: m};

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() {
      setState(() => _searchQuery = _searchCtrl.text.trim().toLowerCase());
    });
    _initLocationAndFetch();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initializedFromArgs) {
      _initializedFromArgs = true;
      final args = ModalRoute.of(context)?.settings.arguments;
      String? initialCat;
      int? initialCatId;
      if (args is String && args.trim().isNotEmpty) {
        initialCat = args.trim();
      } else if (args is Map) {
        initialCat = args['category']?.toString().trim();
        initialCatId = int.tryParse(args['category_id']?.toString() ?? '');
      }
      if (initialCat != null && initialCat.isNotEmpty) {
        _selectedCategory = initialCat;
        if (!_categories.contains(_selectedCategory)) {
          _categories.add(_selectedCategory);
        }
      }
      if (initialCatId != null) {
        _selectedCategoryId = initialCatId;
      }
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _initLocationAndFetch() async {
    if (widget.initialLat != null && widget.initialLng != null) {
      if (!mounted) return;
      setState(() {
        _lat = widget.initialLat!;
        _lng = widget.initialLng!;
      });
      await _fetchMerchants();
      return;
    }

    double lat = 6.5244;
    double lng = 3.3792;

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (serviceEnabled) {
        var permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }
        if (permission == LocationPermission.whileInUse ||
            permission == LocationPermission.always) {
          final position = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              timeLimit: Duration(seconds: 5),
            ),
          );
          lat = position.latitude;
          lng = position.longitude;
        }
      }
    } catch (e) {
      debugPrint('Location detection error: $e');
    }

    if (!mounted) return;
    setState(() {
      _lat = lat;
      _lng = lng;
    });
    await _fetchMerchants();
  }

  Future<void> _fetchMerchants() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final token = context.read<AuthStore>().token;
      final api = widget.apiClient ?? ApiClient(baseUrl: apiBase, authToken: token);
      final response =
          await api.get('/merchants?lat=$_lat&lng=$_lng&radius_km=100');
      if (!mounted) return;

      final merchantsField = response['merchants'];
      final List rawList;
      if (merchantsField is List) {
        rawList = merchantsField;
      } else if (merchantsField is Map && merchantsField['data'] is List) {
        rawList = merchantsField['data'] as List;
      } else if (merchantsField is Map) {
        rawList = merchantsField.values.whereType<Map>().toList();
      } else if (response['data'] is List) {
        rawList = response['data'] as List;
      } else {
        rawList = const [];
      }
      final loaded = rawList
          .whereType<Map<String, dynamic>>()
          .map((j) => Merchant.fromJson(j))
          .toList();

      final trendingField = response['trending_items'] ?? response['items'];
      final List rawItemsList;
      if (trendingField is List) {
        rawItemsList = trendingField;
      } else if (trendingField is Map && trendingField['data'] is List) {
        rawItemsList = trendingField['data'] as List;
      } else {
        rawItemsList = const [];
      }
      final loadedItems = rawItemsList
          .whereType<Map<String, dynamic>>()
          .map((j) => MenuItem.fromJson(j))
          .toList();


      List<String> loadedCats = ['All'];
      final Map<String, int> catIdMap = {};

      if (response['categories'] is List) {
        for (final c in (response['categories'] as List)) {
          final name = (c is Map ? c['name']?.toString().trim() : c?.toString().trim()) ?? '';
          if (name.isEmpty || name.toLowerCase() == 'null') continue;
          if (!loadedCats.any((s) => s.toLowerCase() == name.toLowerCase())) {
            loadedCats.add(name);
          }
          final id = c is Map ? int.tryParse(c['id']?.toString() ?? '') : null;
          if (id != null) catIdMap[name.toLowerCase()] = id;
        }
      }
      for (final m in loaded) {
        final name = m.categoryName.trim();
        if (name.isNotEmpty && name.toLowerCase() != 'null') {
          if (!loadedCats.any((s) => s.toLowerCase() == name.toLowerCase())) {
            loadedCats.add(name);
          }
          if (m.categoryId != null) {
            catIdMap.putIfAbsent(name.toLowerCase(), () => m.categoryId!);
          }
        }
      }

      if (_selectedCategory != 'All' && !loadedCats.contains(_selectedCategory)) {
        loadedCats.add(_selectedCategory);
      }

      setState(() {
        _merchants = loaded;
        _trendingItems = loadedItems;
        _categories = loadedCats;
        _categoryIdByName
          ..clear()
          ..addAll(catIdMap);
        // Resolve ID for the current selection if not yet set.
        if (_selectedCategoryId == null && _selectedCategory != 'All') {
          _selectedCategoryId = catIdMap[_selectedCategory.trim().toLowerCase()];
        }
      });
    } catch (e) {
      debugPrint('Fetch merchants error: $e');
      if (!mounted) return;
      setState(() => _error = userFacingError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<MenuItem> _getFilteredItems() {
    var list = _trendingItems.where((item) {
      final merchant = _merchantMap[item.merchantId];
      final itemCat = (item.category ?? '').trim().toLowerCase();
      final merchCat = (merchant?.categoryName ?? item.merchantCategory ?? '').trim().toLowerCase();
      final sel = _selectedCategory.trim().toLowerCase();

      final bool matchCat;
      if (_selectedCategory == 'All') {
        matchCat = true;
      } else {
        final matchById = _selectedCategoryId != null &&
            ((item.merchantCategoryId != null && item.merchantCategoryId == _selectedCategoryId) ||
             (merchant != null && merchant.categoryIds.contains(_selectedCategoryId)));
        final matchByName = itemCat == sel ||
            merchCat == sel ||
            (sel.contains('groc') && (itemCat.contains('groc') || merchCat.contains('groc'))) ||
            ((sel.contains('food') || sel.contains('rest')) &&
                (itemCat.contains('food') || itemCat.contains('meal') || merchCat.contains('food') || merchCat.contains('rest'))) ||
            (sel.contains('pharm') &&
                (itemCat.contains('pharm') || itemCat.contains('pain') || itemCat.contains('med') || merchCat.contains('pharm'))) ||
            itemCat.contains(sel) ||
            merchCat.contains(sel);

        matchCat = matchById || matchByName;
      }

      final matchSearch = _searchQuery.isEmpty ||
          item.name.toLowerCase().contains(_searchQuery) ||
          (item.description?.toLowerCase().contains(_searchQuery) ?? false) ||
          itemCat.contains(_searchQuery) ||
          merchCat.contains(_searchQuery) ||
          (merchant?.businessName ?? item.merchantName ?? '').toLowerCase().contains(_searchQuery);

      return matchCat && matchSearch;
    }).toList();

    switch (_sortBy) {
      case MarketplaceSort.nearest:
        break;
      case MarketplaceSort.topRated:
        list.sort((a, b) {
          final rA = _merchantMap[a.merchantId]?.rating ?? 0.0;
          final rB = _merchantMap[b.merchantId]?.rating ?? 0.0;
          return rB.compareTo(rA);
        });
        break;
      case MarketplaceSort.fastest:
        list.sort((a, b) {
          final tA = _merchantMap[a.merchantId]?.estimatedMinutes ?? 999;
          final tB = _merchantMap[b.merchantId]?.estimatedMinutes ?? 999;
          return tA.compareTo(tB);
        });
        break;
    }
    return list;
  }

  void _openMerchant(Merchant m) {
    Navigator.pushNamed(
      context,
      '/merchant',
      arguments: m,
    );
  }

  @override
  Widget build(BuildContext context) {
    final filteredItems = _getFilteredItems();
    final cart = context.watch<CartNotifier?>();
    final activeOrders =
        context.watch<OrderStateNotifier?>()?.activeOrders ?? [];
    final embedded = widget.embeddedMode;

    return Scaffold(
      backgroundColor: AppTheme.bg,
      bottomNavigationBar: (cart != null && cart.itemCount > 0)
          ? Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 10,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: ElevatedButton(
                  onPressed: () => Navigator.pushNamed(context, '/checkout'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.rMd),
                    ),
                    elevation: 0,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '${cart.itemCount} ${cart.itemCount == 1 ? "item" : "items"}',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      Text(
                        'View Cart',
                        style: GoogleFonts.inter(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        formatNaira(cart.total),
                        style: GoogleFonts.inter(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            )
          : null,
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: _fetchMerchants,
          color: AppTheme.primary,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (!embedded) _buildHeader(),
              SliverToBoxAdapter(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 800),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      child: _buildSearchBar(),
                    ),
                  ),
                ),
              ),
              // Promo slider (always shown when not searching)
              if (!_loading && _error == null && _searchQuery.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(0, 4, 0, 0),
                    child: PromoSliderWidget(
                      slides: [
                        PromoSlide(
                          gradient: const [Color(0xFF3E0B16), Color(0xFF6B1426)],
                          badgeText: '🎉 Special Offer',
                          title: '40-50% Flat Discount',
                          subtitle: 'On select meals & collections',
                          buttonText: 'Shop Now',
                          tagline: 'NEW ARRIVAL\nCOLLECTIONS',
                          icon: Icons.local_offer_rounded,
                          onTap: () {
                            if (_categories.length > 1) {
                              final cat = _categories[1];
                              setState(() {
                                _selectedCategory = cat;
                                _selectedCategoryId = _categoryIdByName[cat.trim().toLowerCase()];
                              });
                            }
                          },
                        ),
                        PromoSlide(
                          gradient: const [Color(0xFF034A1B), Color(0xFF058A36)],
                          badgeText: '⚡ Flash Delivery',
                          title: 'Free delivery today!',
                          subtitle: 'On orders above ₦3,000',
                          buttonText: 'Order Now',
                          tagline: 'FAST DOORSTEP\nDELIVERY',
                          icon: Icons.local_shipping_rounded,
                          onTap: () {
                            if (_merchants.isNotEmpty) {
                              _openMerchant(_merchants.first);
                            }
                          },
                        ),
                        PromoSlide(
                          gradient: const [Color(0xFF0F172A), Color(0xFF1E3A5F)],
                          badgeText: '🛍️ Fresh Picks',
                          title: 'Groceries in 30 mins',
                          subtitle: 'From top stores near you',
                          buttonText: 'Shop Now',
                          tagline: 'FRESH STOCKS\nDAILY',
                          icon: Icons.shopping_basket_rounded,
                          onTap: () {
                            final groceryCat = _categories.firstWhere(
                              (c) => c.toLowerCase().contains('groc'),
                              orElse: () => 'All',
                            );
                            setState(() {
                              _selectedCategory = groceryCat;
                              _selectedCategoryId = groceryCat == 'All'
                                  ? null
                                  : _categoryIdByName[groceryCat.trim().toLowerCase()];
                            });
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              if (!_loading && _error == null && _searchQuery.isEmpty) ...[
                if (_merchants.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: _buildFeaturedSection(),
                  ),
                ],
                if (activeOrders.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: _buildActiveOrdersSection(activeOrders),
                  ),
                ],
                SliverToBoxAdapter(
                  child: _buildCategoryPills(),
                ),
              ],
              if (_error == null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.trending_up_rounded,
                                color: AppTheme.primary, size: 20),
                            const SizedBox(width: 6),
                            Text(
                              _selectedCategory == 'All'
                                  ? 'Trending Items (${filteredItems.length})'
                                  : 'Trending $_selectedCategory (${filteredItems.length})',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                                color: AppTheme.text,
                              ),
                            ),
                          ],
                        ),
                        _buildSortButton(),
                      ],
                    ),
                  ),
                ),
              if (_loading)
                _buildShimmerGrid()
              else if (_error != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 600),
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.grey.shade300),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.04),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          padding: const EdgeInsets.all(8),
                          child: NetworkErrorNotice(
                            message: _error!,
                            onRetry: _fetchMerchants,
                            onSignIn: isAuthError(_error)
                                ? () => Navigator.pushNamed(context, '/login')
                                : null,
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else if (filteredItems.isEmpty)
                _buildEmptyState()
              else
                _buildTrendingItemGrid(filteredItems),
              const SliverToBoxAdapter(
                child: SizedBox(height: 32),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return SliverToBoxAdapter(
      child: PremiumHeader(
        title: 'Marketplace',
        subtitle: 'Order meals, groceries & essentials delivered fast',
      ),
    );
  }

  Widget _buildSearchBar() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppTheme.rMd),
        boxShadow: AppTheme.shadowSm,
        border: Border.all(color: AppTheme.borderLight),
      ),
      child: TextField(
        controller: _searchCtrl,
        style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w500),
        decoration: InputDecoration(
          hintText: 'Search restaurants, groceries, items...',
          hintStyle: GoogleFonts.inter(
            color: AppTheme.muted,
            fontSize: 14,
          ),
          prefixIcon: const Icon(
            Icons.search_rounded,
            color: AppTheme.primary,
            size: 22,
          ),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.clear_rounded, size: 20),
                  onPressed: () => _searchCtrl.clear(),
                )
              : null,
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
        ),
      ),
    );
  }

  Widget _buildFeaturedSection() {
    final featured = _merchants.where((m) => m.isOpen).take(5).toList();
    if (featured.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              const Icon(Icons.local_fire_department_rounded,
                  color: Color(0xFFF59E0B), size: 20),
              const SizedBox(width: 6),
              Text(
                'Featured Places',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  color: AppTheme.text,
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 140,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            itemCount: featured.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, i) {
              final m = featured[i];
              return MarketplaceBannerCard(
                imageUrl: m.bannerUrl ?? m.logoUrl,
                title: m.businessName,
                subtitle: '${m.categoryName} • ${m.prepTimeDisplay}',
                onTap: () => _openMerchant(m),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _buildActiveOrdersSection(List<MerchantOrder> activeOrders) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              const PulsingDot(color: AppTheme.primary, size: 8),
              const SizedBox(width: 8),
              Text(
                'Active Orders',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  color: AppTheme.text,
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 80,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            itemCount: activeOrders.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (context, i) {
              final order = activeOrders[i];
              return GestureDetector(
                onTap: () {
                  Navigator.pushNamed(
                    context,
                    '/order-tracking',
                    arguments: order.id,
                  );
                },
                child: Container(
                  width: 220,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(AppTheme.rMd),
                    border: Border.all(color: AppTheme.primary, width: 1.2),
                    boxShadow: AppTheme.shadowSm,
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppTheme.primarySoft,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.delivery_dining_rounded,
                          color: AppTheme.primary,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              order.merchantName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                            Text(
                              'Track order • ${formatNaira(order.total)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                color: AppTheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _buildCategoryPills() {
    return SizedBox(
      height: 42,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        itemCount: _categories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final cat = _categories[i];
          final isSelected = cat == _selectedCategory;
          return ChoiceChip(
            label: Text(
              cat,
              style: GoogleFonts.inter(
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                fontSize: 13,
                color: isSelected ? Colors.white : AppTheme.text,
              ),
            ),
            selected: isSelected,
            selectedColor: AppTheme.primary,
            backgroundColor: Colors.white,
            side: BorderSide(
              color: isSelected ? AppTheme.primary : AppTheme.borderLight,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            onSelected: (val) {
              if (val) {
                setState(() {
                  _selectedCategory = cat;
                  _selectedCategoryId = cat == 'All' ? null : _categoryIdByName[cat.trim().toLowerCase()];
                });
              }
            },
          );
        },
      ),
    );
  }

  Widget _buildSortButton() {
    return PopupMenuButton<MarketplaceSort>(
      initialValue: _sortBy,
      onSelected: (val) => setState(() => _sortBy = val),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.rMd),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppTheme.borderLight),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.sort_rounded, color: AppTheme.primary, size: 16),
            const SizedBox(width: 4),
            Text(
              switch (_sortBy) {
                MarketplaceSort.nearest => 'Nearest',
                MarketplaceSort.topRated => 'Top Rated',
                MarketplaceSort.fastest => 'Fastest',
              },
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppTheme.text,
              ),
            ),
          ],
        ),
      ),
      itemBuilder: (context) => [
        const PopupMenuItem(
          value: MarketplaceSort.nearest,
          child: Text('Nearest first'),
        ),
        const PopupMenuItem(
          value: MarketplaceSort.topRated,
          child: Text('Top rated'),
        ),
        const PopupMenuItem(
          value: MarketplaceSort.fastest,
          child: Text('Fastest delivery'),
        ),
      ],
    );
  }

  Widget _buildTrendingItemGrid(List<MenuItem> list) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.72,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, i) => _buildTrendingItemCard(list[i]),
          childCount: list.length,
        ),
      ),
    );
  }

  Widget _buildTrendingItemCard(MenuItem item) {
    final cart = context.watch<CartNotifier?>();
    final inCartQty = cart?.quantityOf(item.id) ?? 0;
    final merchant = _merchantMap[item.merchantId];
    final merchantName = merchant?.businessName ?? item.merchantName ?? 'Vendor';
    final categoryName = item.category ?? merchant?.categoryName ?? item.merchantCategory ?? '';
    final isSoldOut = !item.isAvailable ||
        (item.trackStock && item.stockLeft != null && item.stockLeft == 0);

    return Semantics(
      button: true,
      label: '${item.name}, ${formatNaira(item.price)}, $merchantName, $categoryName. Tap to view details.',
      child: GestureDetector(
        onTap: () => _showItemDetailSheet(item),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppTheme.rMd),
            boxShadow: AppTheme.shadowSm,
            border: Border.all(
              color: inCartQty > 0 ? AppTheme.primary.withValues(alpha: 0.4) : AppTheme.borderLight,
              width: inCartQty > 0 ? 1.5 : 1.0,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 5,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (item.imageUrl != null && item.imageUrl!.isNotEmpty)
                      CachedNetworkImage(
                        imageUrl: item.imageUrl!,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => _itemCardPlaceholder(categoryName),
                      )
                    else
                      _itemCardPlaceholder(categoryName),
                    if (item.requiresPrescription)
                      Positioned(
                        top: 8,
                        left: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppTheme.error,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'Rx Required',
                            style: GoogleFonts.inter(
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    if (inCartQty > 0)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppTheme.primary,
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: AppTheme.shadowSm,
                          ),
                          child: Text(
                            '$inCartQty in cart',
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                flex: 4,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: AppTheme.text,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            categoryName.isNotEmpty
                                ? '$merchantName • $categoryName'
                                : merchantName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              color: AppTheme.muted,
                            ),
                          ),
                        ],
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            formatNaira(item.price),
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.primary,
                            ),
                          ),
                          GestureDetector(
                            onTap: isSoldOut
                                ? null
                                : () {
                                    if (item.hasOptions) {
                                      _showFullItemDetailSheet(item, merchantName);
                                      return;
                                    }
                                    HapticFeedback.selectionClick();
                                    if (cart != null) {
                                      cart.addItem(item, merchantName);
                                      ScaffoldMessenger.of(context).hideCurrentSnackBar();
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text('Added ${item.name} to cart'),
                                          duration: const Duration(seconds: 2),
                                          action: SnackBarAction(
                                            label: 'View Cart',
                                            textColor: Colors.white,
                                            onPressed: () => Navigator.pushNamed(context, '/checkout'),
                                          ),
                                        ),
                                      );
                                    }
                                  },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: isSoldOut ? AppTheme.surfaceVariant : AppTheme.primarySoft,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isSoldOut ? AppTheme.border : AppTheme.primary.withValues(alpha: 0.3),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.add_rounded,
                                    size: 14,
                                    color: isSoldOut ? AppTheme.muted : AppTheme.primary,
                                  ),
                                  const SizedBox(width: 2),
                                  Text(
                                    isSoldOut ? 'Sold out' : 'Add',
                                    style: GoogleFonts.inter(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: isSoldOut ? AppTheme.muted : AppTheme.primary,
                                    ),
                                  ),
                                ],
                              ),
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

  Widget _itemCardPlaceholder(String category) {
    IconData icon = Icons.fastfood_rounded;
    final catLower = category.toLowerCase();
    if (catLower.contains('groc')) {
      icon = Icons.shopping_basket_rounded;
    } else if (catLower.contains('pharm') || catLower.contains('med') || catLower.contains('pain')) {
      icon = Icons.medical_services_rounded;
    }

    return Container(
      color: AppTheme.primarySoft,
      child: Center(
        child: Icon(
          icon,
          color: AppTheme.primary,
          size: 32,
        ),
      ),
    );
  }

  void _showItemDetailSheet(MenuItem item) {
    final merchant = _merchantMap[item.merchantId];
    final merchantName = merchant?.businessName ?? item.merchantName ?? 'Vendor';

    if (item.hasOptions) {
      _showFullItemDetailSheet(item, merchantName);
      return;
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _MarketplaceItemDetailSheet(
        item: item,
        merchantName: merchantName,
        onAddToCart: (qty) {
          Navigator.pop(ctx);
          final cart = context.read<CartNotifier?>();
          if (cart != null) {
            for (int i = 0; i < qty; i++) {
              cart.addItem(item, merchantName);
            }
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Added $qty x ${item.name} to cart'),
                duration: const Duration(seconds: 2),
                action: SnackBarAction(
                  label: 'View Cart',
                  textColor: Colors.white,
                  onPressed: () => Navigator.pushNamed(context, '/checkout'),
                ),
              ),
            );
          }
        },
      ),
    );
  }

  void _showFullItemDetailSheet(MenuItem item, String merchantName) async {
    final cart = context.read<CartNotifier?>();
    final selection = await ItemDetailsSheet.show(
      context,
      item: item,
      merchantName: merchantName,
    );
    if (selection != null && mounted && cart != null) {
      cart.addSelection(selection, merchantName);
    }
  }

  Widget _buildShimmerGrid() {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.76,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, i) => Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(AppTheme.rMd),
            ),
            child: const Column(
              children: [
                Expanded(
                  flex: 5,
                  child: ShimmerLoader(
                    radius: 12,
                    height: double.infinity,
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: Padding(
                    padding: EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ShimmerLoader(height: 14, width: 100),
                        SizedBox(height: 6),
                        ShimmerLoader(height: 10, width: 60),
                        Spacer(),
                        ShimmerLoader(height: 10, width: 80),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          childCount: 6,
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return SliverToBoxAdapter(
      child: EmptyStateWidget(
        icon: Icons.shopping_bag_outlined,
        iconColor: AppTheme.muted,
        title: 'No items found',
        subtitle: _searchQuery.isNotEmpty
            ? 'Try searching for something else.'
            : 'There are no trending items in this category right now.',
      ),
    );
  }
}

class _MarketplaceItemDetailSheet extends StatefulWidget {
  final MenuItem item;
  final String merchantName;
  final ValueChanged<int> onAddToCart;

  const _MarketplaceItemDetailSheet({
    required this.item,
    required this.merchantName,
    required this.onAddToCart,
  });

  @override
  State<_MarketplaceItemDetailSheet> createState() => _MarketplaceItemDetailSheetState();
}

class _MarketplaceItemDetailSheetState extends State<_MarketplaceItemDetailSheet> {
  int _quantity = 1;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final total = item.price * _quantity;
    final isSoldOut = !item.isAvailable ||
        (item.trackStock && item.stockLeft != null && item.stockLeft == 0);
    final maxQuantity =
        (item.trackStock && item.stockLeft != null) ? item.stockLeft! : null;

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppTheme.rXl)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SheetHandle(),
          if (item.imageUrl != null && item.imageUrl!.isNotEmpty) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(AppTheme.rLg),
              child: SizedBox(
                width: double.infinity,
                height: 180,
                child: CachedNetworkImage(
                  imageUrl: item.imageUrl!,
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) => Container(
                    color: AppTheme.primarySoft,
                    child: const Icon(Icons.fastfood_rounded,
                        color: AppTheme.primary, size: 48),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      style: GoogleFonts.inter(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.text,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.merchantName,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (item.requiresPrescription)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.errorLight,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    'Rx Required',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.error,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            formatNaira(item.price),
            style: GoogleFonts.inter(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppTheme.primary,
            ),
          ),
          if (item.description != null && item.description!.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              item.description!,
              style: GoogleFonts.inter(
                fontSize: 13,
                color: AppTheme.muted,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                decoration: BoxDecoration(
                  border: Border.all(color: AppTheme.border),
                  borderRadius: BorderRadius.circular(AppTheme.rMd),
                ),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.remove_rounded, size: 18),
                      onPressed: _quantity > 1
                          ? () {
                              HapticFeedback.selectionClick();
                              setState(() => _quantity--);
                            }
                          : null,
                    ),
                    Text(
                      '$_quantity',
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.text,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.add_rounded, size: 18),
                      onPressed: (maxQuantity == null || _quantity < maxQuantity)
                          ? () {
                              HapticFeedback.selectionClick();
                              setState(() => _quantity++);
                            }
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: ElevatedButton(
                    onPressed: isSoldOut ? null : () => widget.onAddToCart(_quantity),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppTheme.rMd),
                      ),
                      elevation: 0,
                    ),
                    child: Text(
                      isSoldOut ? 'Sold out' : 'Add to Cart • ${formatNaira(total)}',
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
