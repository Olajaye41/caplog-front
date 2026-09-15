import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';

import 'package:core/api_client.dart';
import 'package:core/models/merchant.dart';
import 'package:core/models/menu_item.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/marketplace_widgets.dart';
import 'package:core/utils/error_message.dart';
import 'package:core/auth_store.dart';

import '../api_config.dart';
import '../providers/cart_notifier.dart';
import '../widgets/cart_conflict_dialog.dart';

class MerchantProfileScreen extends StatefulWidget {
  final ApiClient? apiClient;
  const MerchantProfileScreen({super.key, this.apiClient});

  @override
  State<MerchantProfileScreen> createState() => _MerchantProfileScreenState();
}

class _MerchantProfileScreenState extends State<MerchantProfileScreen>
    with SingleTickerProviderStateMixin {
  Merchant? _merchant;
  int? _merchantId;
  bool _loading = true;
  String? _error;
  Map<String, List<MenuItem>> _groupedMenu = {};
  List<String> _categories = ['All'];
  String _selectedCategory = 'All';
  TabController? _tabController;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_merchantId != null) return;
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Merchant) {
      _merchant = args;
      _merchantId = args.id;
      _fetchMenu();
    } else if (args is Map) {
      if (args['merchant'] is Merchant) {
        _merchant = args['merchant'];
        _merchantId = _merchant!.id;
      } else {
        _merchantId = args['id'] ?? args['merchant_id'];
      }
      _fetchMenu();
    } else if (args is int) {
      _merchantId = args;
      _fetchMenu();
    } else {
      setState(() {
        _loading = false;
        _error = 'No vendor was specified for this page.';
      });
    }
  }

  @override
  void dispose() {
    _tabController?.dispose();
    super.dispose();
  }

  Future<void> _fetchMenu() async {
    if (_merchantId == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final token = context.read<AuthStore>().token;
      final api = widget.apiClient ?? ApiClient(baseUrl: apiBase, authToken: token);

      final responses = await Future.wait([
        api.get('/merchants/$_merchantId/menu'),
        if (_merchant == null) api.get('/merchants/$_merchantId') else Future.value(null),
      ]);

      final menuRes = responses[0];
      final merchantRes = responses.length > 1 ? responses[1] : null;

      if (merchantRes != null && merchantRes is Map) {
        final mData = merchantRes['merchant'] ?? merchantRes;
        _merchant = Merchant.fromJson(Map<String, dynamic>.from(mData));
      }

      final menuData =
          menuRes['menu'] ?? menuRes['items'] ?? menuRes['menu_items'] ?? [];
      final Map<String, List<MenuItem>> grouped = {};

      if (menuData is Map) {
        menuData.forEach((category, items) {
          if (items is List) {
            grouped[category.toString()] = items
                .whereType<Map>()
                .map((j) => MenuItem.fromJson(Map<String, dynamic>.from(j)))
                .toList();
          }
        });
      } else if (menuData is List) {
        for (final item in menuData) {
          if (item is Map) {
            final mi = MenuItem.fromJson(Map<String, dynamic>.from(item));
            final cat = mi.category ?? 'Menu';
            grouped.putIfAbsent(cat, () => []).add(mi);
          }
        }
      }

      final allCats = ['All', ...grouped.keys];

      if (!mounted) return;
      _tabController?.dispose();
      _tabController = TabController(length: allCats.length, vsync: this);
      _tabController!.addListener(() {
        if (!_tabController!.indexIsChanging) {
          setState(() {
            _selectedCategory = allCats[_tabController!.index];
          });
        }
      });

      setState(() {
        _groupedMenu = grouped;
        _categories = allCats;
        _loading = false;
      });
    } catch (e) {
      debugPrint('Error loading merchant menu: $e');
      if (!mounted) return;
      setState(() {
        _error = userFacingError(e);
        _loading = false;
      });
    }
  }

  Future<void> _handleAddToCart(MenuItem item, [int qty = 1]) async {
    HapticFeedback.lightImpact();
    final cart = context.read<CartNotifier>();
    final merchantName = _merchant?.businessName ?? 'Merchant';

    final conflict = cart.checkConflict(item, merchantName);
    if (conflict != null) {
      final shouldSwitch = await CartConflictDialog.show(
        context,
        existingMerchantName: conflict.existingMerchantName,
        incomingMerchantName: conflict.incomingMerchantName,
      );
      if (shouldSwitch) {
        cart.forceSwitch(item, merchantName);
        for (var i = 1; i < qty; i++) {
          cart.addItem(item, merchantName);
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Started new order from $merchantName'),
              duration: const Duration(seconds: 2),
            ),
          );
        }
      }
      return;
    }

    for (var i = 0; i < qty; i++) {
      cart.addItem(item, merchantName);
    }
  }

  void _showItemDetailSheet(MenuItem item) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _ItemDetailSheet(
        item: item,
        merchantName: _merchant?.businessName ?? 'Merchant',
        onAddToCart: (qty) {
          Navigator.pop(ctx);
          _handleAddToCart(item, qty);
        },
      ),
    );
  }

  void _goToCheckout() {
    if (_merchant != null && !_merchant!.isOpen) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This merchant is currently closed')),
      );
      return;
    }
    final cart = context.read<CartNotifier>();
    final merchantArg =
        (_merchant != null && cart.merchantIds.contains(_merchant!.id))
            ? _merchant
            : null;
    Navigator.pushNamed(
      context,
      '/checkout',
      arguments: merchantArg,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartNotifier>();
    final merchant = _merchant;

    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: Stack(
        children: [
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else if (_error != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: NetworkErrorNotice(
                  message: _error!,
                  onRetry: _fetchMenu,
                  onSignIn: isAuthError(_error)
                      ? () => Navigator.pushNamed(context, '/login')
                      : null,
                ),
              ),
            )
          else
            NestedScrollView(
              headerSliverBuilder: (context, innerBoxIsScrolled) {
                return [
                  _buildSliverAppBar(merchant),
                  SliverToBoxAdapter(
                    child: _buildMerchantHeaderCard(merchant),
                  ),
                  if (_categories.length > 1)
                    SliverPersistentHeader(
                      pinned: true,
                      delegate: _CategoryTabHeaderDelegate(
                        categories: _categories,
                        selectedCategory: _selectedCategory,
                        onSelect: (cat) {
                          HapticFeedback.selectionClick();
                          setState(() => _selectedCategory = cat);
                          final idx = _categories.indexOf(cat);
                          if (idx >= 0 && _tabController != null) {
                            _tabController!.animateTo(idx);
                          }
                        },
                      ),
                    ),
                ];
              },
              body: _buildMenuBody(cart),
            ),
          if ((_loading || _error != null) && Navigator.of(context).canPop())
            Positioned(
              top: 8,
              left: 8,
              child: SafeArea(
                child: Material(
                  color: Colors.white,
                  shape: const CircleBorder(),
                  elevation: 2,
                  child: IconButton(
                    icon: const Icon(Icons.arrow_back_rounded),
                    color: AppTheme.text,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: CartFAB(
              itemCount: cart.itemCount,
              totalPrice: cart.total,
              onTap: _goToCheckout,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSliverAppBar(Merchant? merchant) {
    return SliverAppBar(
      expandedHeight: 260,
      pinned: true,
      stretch: true,
      backgroundColor: AppTheme.primary,
      elevation: 0,
      leading: Padding(
        padding: const EdgeInsets.all(8),
        child: GestureDetector(
          onTap: () => Navigator.pop(context),
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.45),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.arrow_back_ios_new_rounded,
              color: Colors.white,
              size: 16,
            ),
          ),
        ),
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: GestureDetector(
            onTap: () => _showMerchantInfoSheet(merchant),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.45),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.info_outline_rounded,
                color: Colors.white,
                size: 20,
              ),
            ),
          ),
        ),
      ],
      flexibleSpace: FlexibleSpaceBar(
        background: Stack(
          fit: StackFit.expand,
          children: [
            if (merchant?.bannerUrl != null || merchant?.logoUrl != null)
              CachedNetworkImage(
                imageUrl: merchant?.bannerUrl ?? merchant!.logoUrl!,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => _bannerFallback(),
              )
            else
              _bannerFallback(),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.4),
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.6),
                    ],
                    stops: const [0.0, 0.4, 1.0],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bannerFallback() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [AppTheme.primary, AppTheme.primaryDark],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: const Center(
        child: Icon(Icons.storefront_rounded, size: 64, color: Colors.white24),
      ),
    );
  }

  Widget _buildMerchantHeaderCard(Merchant? merchant) {
    if (merchant == null) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppTheme.shadowMd,
        border: Border.all(color: AppTheme.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      merchant.businessName,
                      style: GoogleFonts.inter(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                        color: AppTheme.text,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppTheme.primarySoft,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            merchant.categoryName,
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              // Open/Closed badge
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: merchant.isOpen ? AppTheme.primarySoft : Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PulsingDot(
                      color: merchant.isOpen ? AppTheme.primary : Colors.grey,
                      size: 6,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      merchant.isOpen ? 'Open Now' : 'Closed',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: merchant.isOpen ? AppTheme.primary : Colors.grey.shade700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Stats row
          Container(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
            decoration: BoxDecoration(
              color: AppTheme.surfaceElevated,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                if (merchant.rating != null && merchant.rating! > 0) ...
                  [
                    _StatItem(
                      icon: Icons.star_rounded,
                      iconColor: const Color(0xFFF59E0B),
                      value: merchant.rating!.toStringAsFixed(1),
                      label: '${merchant.reviewCount ?? 0} reviews',
                    ),
                    _statDivider(),
                  ],
                _StatItem(
                  icon: Icons.schedule_rounded,
                  iconColor: AppTheme.primary,
                  value: merchant.prepTimeDisplay,
                  label: 'Est. delivery',
                ),
                _statDivider(),
                _StatItem(
                  icon: Icons.delivery_dining_rounded,
                  iconColor: const Color(0xFF0D47A1),
                  value: 'Doorstep',
                  label: 'Delivery',
                ),
              ],
            ),
          ),
          if (merchant.description != null && merchant.description!.isNotEmpty) ...
            [
              const SizedBox(height: 12),
              Text(
                merchant.description!,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: AppTheme.muted,
                  height: 1.4,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
        ],
      ),
    );
  }

  Widget _statDivider() => Container(height: 32, width: 1, color: AppTheme.border);

  Widget _buildMenuBody(CartNotifier cart) {
    if (_groupedMenu.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.restaurant_menu_rounded,
                  size: 48, color: AppTheme.muted.withValues(alpha: 0.5)),
              const SizedBox(height: 12),
              Text(
                'No menu items available',
                style: GoogleFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.text,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final categoriesToDisplay = _selectedCategory == 'All'
        ? _groupedMenu.keys.toList()
        : [_selectedCategory];

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
      itemCount: categoriesToDisplay.length,
      itemBuilder: (context, catIdx) {
        final catName = categoriesToDisplay[catIdx];
        final items = _groupedMenu[catName] ?? [];
        if (items.isEmpty) return const SizedBox.shrink();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 16, 4, 10),
              child: Text(
                catName,
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.text,
                ),
              ),
            ),
            ...items.map((item) => _buildMenuItemCard(item, cart)),
          ],
        );
      },
    );
  }

  Widget _buildMenuItemCard(MenuItem item, CartNotifier cart) {
    final qty = cart.quantityOf(item.id);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppTheme.rMd),
        border: Border.all(color: AppTheme.borderLight),
        boxShadow: AppTheme.shadowSm,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(AppTheme.rMd),
        child: InkWell(
          onTap: () => _showItemDetailSheet(item),
          borderRadius: BorderRadius.circular(AppTheme.rMd),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.name,
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                                color: AppTheme.text,
                              ),
                            ),
                          ),
                          if (item.requiresPrescription)
                            Container(
                              margin: const EdgeInsets.only(left: 6),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppTheme.errorLight,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text(
                                'Rx Required',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.error,
                                ),
                              ),
                            )
                          else if (!item.requiresPrep)
                            Container(
                              margin: const EdgeInsets.only(left: 6),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppTheme.success.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text(
                                'Instant',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.success,
                                ),
                              ),
                            )
                          else if (item.prepTimeMinutes > 0)
                            Container(
                              margin: const EdgeInsets.only(left: 6),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppTheme.surfaceSubtle,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                '${item.prepTimeMinutes}m prep',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.muted,
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (item.description != null &&
                          item.description!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          item.description!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: AppTheme.muted,
                            height: 1.3,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Text(
                        '₦${item.price.toStringAsFixed(0)}',
                        style: GoogleFonts.inter(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                          color: AppTheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Column(
                  children: [
                    if (item.imageUrl != null && item.imageUrl!.isNotEmpty)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: SizedBox(
                          width: 80,
                          height: 72,
                          child: CachedNetworkImage(
                            imageUrl: item.imageUrl!,
                            fit: BoxFit.cover,
                            errorWidget: (_, __, ___) => _itemPlaceholder(),
                          ),
                        ),
                      )
                    else
                      _itemPlaceholder(),
                    const SizedBox(height: 8),
                    if (qty > 0)
                      Container(
                        decoration: BoxDecoration(
                          color: AppTheme.primary,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            GestureDetector(
                              onTap: () => cart.removeItem(item.id),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                child: Icon(Icons.remove,
                                    size: 14, color: Colors.white),
                              ),
                            ),
                            Text(
                              '$qty',
                              style: GoogleFonts.inter(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                              ),
                            ),
                            GestureDetector(
                              onTap: () => _handleAddToCart(item),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                child: Icon(Icons.add,
                                    size: 14, color: Colors.white),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      ElevatedButton(
                        onPressed:
                            item.isAvailable ? () => _handleAddToCart(item) : null,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primary,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 6),
                          minimumSize: const Size(60, 28),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                        ),
                        child: Text(
                          item.isAvailable ? 'ADD' : 'OUT',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _itemPlaceholder() {
    return Container(
      width: 80,
      height: 72,
      decoration: BoxDecoration(
        color: AppTheme.primarySoft,
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Icon(
        Icons.restaurant_rounded,
        color: AppTheme.primary,
        size: 26,
      ),
    );
  }

  void _showMerchantInfoSheet(Merchant? merchant) {
    if (merchant == null) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SheetSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              merchant.businessName,
              style: GoogleFonts.inter(
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 12),
            LabeledValue(label: 'Category', value: merchant.categoryName),
            const SizedBox(height: 8),
            LabeledValue(label: 'Address', value: merchant.address),
            const SizedBox(height: 8),
            LabeledValue(
              label: 'Status',
              value: merchant.isOpen ? 'Open Now' : 'Closed',
            ),
            if (merchant.opensAt != null && merchant.closesAt != null) ...[
              const SizedBox(height: 8),
              LabeledValue(
                label: 'Hours',
                value: '${merchant.opensAt} - ${merchant.closesAt}',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CategoryTabHeaderDelegate extends SliverPersistentHeaderDelegate {
  final List<String> categories;
  final String selectedCategory;
  final ValueChanged<String> onSelect;

  _CategoryTabHeaderDelegate({
    required this.categories,
    required this.selectedCategory,
    required this.onSelect,
  });

  @override
  double get minExtent => 48;
  @override
  double get maxExtent => 48;

  @override
  Widget build(
      BuildContext context, double shrinkOffset, bool overlapsContent) {
    return Container(
      color: AppTheme.bg,
      alignment: Alignment.centerLeft,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        itemCount: categories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final cat = categories[i];
          final isSelected = cat == selectedCategory;
          return ChoiceChip(
            label: Text(
              cat,
              style: GoogleFonts.inter(
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                fontSize: 12,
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
              if (val) onSelect(cat);
            },
          );
        },
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _CategoryTabHeaderDelegate oldDelegate) {
    return oldDelegate.selectedCategory != selectedCategory ||
        oldDelegate.categories != categories;
  }
}

class _ItemDetailSheet extends StatefulWidget {
  final MenuItem item;
  final String merchantName;
  final ValueChanged<int> onAddToCart;

  const _ItemDetailSheet({
    required this.item,
    required this.merchantName,
    required this.onAddToCart,
  });

  @override
  State<_ItemDetailSheet> createState() => _ItemDetailSheetState();
}

class _ItemDetailSheetState extends State<_ItemDetailSheet> {
  int _quantity = 1;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final total = item.price * _quantity;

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
                    child: const Icon(Icons.restaurant_rounded,
                        color: AppTheme.primary, size: 48),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          Text(
            item.name,
            style: GoogleFonts.inter(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: AppTheme.text,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                '₦${item.price.toStringAsFixed(0)}',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.primary,
                ),
              ),
              const SizedBox(width: 8),
              if (!item.requiresPrep)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.success.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    'Ready Immediately (No prep)',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.success,
                    ),
                  ),
                )
              else if (item.prepTimeMinutes > 0)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceSubtle,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${item.prepTimeMinutes} mins prep',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.muted,
                    ),
                  ),
                ),
            ],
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
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.add_rounded, size: 18),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        setState(() => _quantity++);
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: ElevatedButton(
                  onPressed: item.isAvailable
                      ? () {
                          HapticFeedback.mediumImpact();
                          widget.onAddToCart(_quantity);
                        }
                      : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.rMd),
                    ),
                  ),
                  child: Text(
                    item.isAvailable
                        ? 'Add to Cart • ₦${total.toStringAsFixed(0)}'
                        : 'Currently Unavailable',
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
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

class _StatItem extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String value;
  final String label;

  const _StatItem({
    required this.icon,
    required this.iconColor,
    required this.value,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: iconColor, size: 18),
        const SizedBox(height: 4),
        Text(
          value,
          style: GoogleFonts.inter(
            fontWeight: FontWeight.w800,
            fontSize: 13,
            color: AppTheme.text,
          ),
        ),
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 11,
            color: AppTheme.muted,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}
