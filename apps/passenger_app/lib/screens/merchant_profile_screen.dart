import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';

import 'package:core/api_client.dart';
import 'package:core/models/merchant.dart';
import 'package:core/models/menu_item.dart';
import 'package:core/models/cart_selection.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/marketplace_widgets.dart';
import 'package:core/utils/error_message.dart';
import 'package:core/utils/money.dart';
import 'package:core/auth_store.dart';

import '../api_config.dart';
import '../providers/cart_notifier.dart';
import '../widgets/item_details_sheet.dart';

class MerchantProfileScreen extends StatefulWidget {
  final ApiClient? apiClient;
  const MerchantProfileScreen({super.key, this.apiClient});

  @override
  State<MerchantProfileScreen> createState() => _MerchantProfileScreenState();
}

class _MerchantProfileScreenState extends State<MerchantProfileScreen> {
  Merchant? _merchant;
  int? _merchantId;
  List<MenuItem> _menu = [];
  Map<String, List<MenuItem>> _groupedMenu = {};
  List<String> _categories = [];
  String _selectedCategory = 'All';
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();

  bool _loading = true;
  String? _error;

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
        final rawId = args['id'] ?? args['merchant_id'];
        _merchantId = rawId is int ? rawId : int.tryParse(rawId?.toString() ?? '');
      }
      if (_merchantId != null) {
        _fetchMenu();
      } else {
        setState(() {
          _loading = false;
          _error = 'No valid vendor was specified for this page.';
        });
      }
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
    _searchCtrl.dispose();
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

      final menuFuture = api.get('/merchants/$_merchantId/menu');
      final merchantFuture = _merchant == null
          ? api.get('/merchants/$_merchantId')
          : Future.value(null);

      final results = await Future.wait([menuFuture, merchantFuture]);
      final menuData = results[0] as Map<String, dynamic>;

      if (_merchant == null && results[1] != null) {
        final merchantData = results[1] as Map<String, dynamic>;
        _merchant = Merchant.fromJson(merchantData['merchant']);
      }

      // The API groups the menu by category ({"Meals": [...]}); older responses are a flat list.
      final rawMenu = menuData['menu'] ?? menuData['items'] ?? menuData['menu_items'];
      final rawList = rawMenu is Map
          ? rawMenu.values.expand((v) => v is List ? v : const []).toList()
          : (rawMenu as List<dynamic>? ?? []);
      final items = rawList
          .map((item) => MenuItem.fromJson(Map<String, dynamic>.from(item as Map)))
          .toList();

      final grouped = <String, List<MenuItem>>{};
      for (final item in items) {
        final cat = (item.category != null && item.category!.trim().isNotEmpty)
            ? item.category!.trim()
            : 'General';
        grouped.putIfAbsent(cat, () => []).add(item);
      }

      final allCats = ['All', ...grouped.keys];

      setState(() {
        _menu = items;
        _groupedMenu = grouped;
        _categories = allCats;
        _selectedCategory = 'All';
        _loading = false;
      });
    } catch (e) {
      setState(() {
        _loading = false;
        _error = userFacingError(e, fallback: 'Failed to load merchant menu.');
      });
    }
  }

  Future<void> _handleAddToCart(MenuItem item, [int qty = 1]) async {
    if (_merchant != null && !_merchant!.isOpen) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This store is currently closed')),
      );
      return;
    }

    if (item.hasOptions) {
      _showItemDetailSheet(item);
      return;
    }

    HapticFeedback.lightImpact();
    final cart = context.read<CartNotifier>();
    final merchantName = _merchant?.businessName ?? 'Merchant';

    for (var i = 0; i < qty; i++) {
      cart.addItem(item, merchantName);
    }
  }

  void _showItemDetailSheet(MenuItem item) async {
    final merchantName = _merchant?.businessName ?? 'Merchant';
    final selection = await ItemDetailsSheet.show(
      context,
      item: item,
      merchantName: merchantName,
    );
    if (selection != null && mounted) {
      context.read<CartNotifier>().addSelection(selection, merchantName);
    }
  }

  void _showItemLinesSheet(MenuItem item) {
    final cart = context.read<CartNotifier>();
    final lines = cart.linesForItem(item.id);
    if (lines.isEmpty) return;
    if (lines.length == 1) {
      cart.decrementLine(lines.first.lineKey);
      return;
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppTheme.rLg)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SheetHandle(),
              const SizedBox(height: 12),
              Text(
                'Select which combination to adjust',
                style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              ...lines.map((line) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                line.optionsSummary.isNotEmpty ? line.optionsSummary : item.name,
                                style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700),
                              ),
                              if (line.note != null && line.note!.isNotEmpty)
                                Text(
                                  'Note: ${line.note}',
                                  style: GoogleFonts.inter(fontSize: 11, color: AppTheme.muted),
                                ),
                              Text(
                                formatNaira(line.unitPrice),
                                style: GoogleFonts.inter(fontSize: 12, color: AppTheme.primary, fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                        Row(
                          children: [
                            SizedBox(
                              width: 44,
                              height: 44,
                              child: IconButton(
                                icon: const Icon(Icons.remove_circle_outline, size: 22, color: AppTheme.primary),
                                onPressed: () {
                                  cart.decrementLine(line.lineKey);
                                  Navigator.pop(ctx);
                                },
                              ),
                            ),
                            Text('${line.quantity}', style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w700)),
                            SizedBox(
                              width: 44,
                              height: 44,
                              child: IconButton(
                                icon: const Icon(Icons.add_circle_outline, size: 22, color: AppTheme.primary),
                                onPressed: () {
                                  cart.addSelection(
                                    CartSelection(
                                      item: line.menuItem,
                                      optionIds: line.optionIds,
                                      selectedOptions: line.selectedOptions,
                                      note: line.note,
                                      quantity: 1,
                                      unitPrice: line.unitPrice,
                                    ),
                                    _merchant?.businessName ?? 'Merchant',
                                  );
                                  Navigator.pop(ctx);
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  )),
            ],
          ),
        ),
      ),
    );
  }

  void _goToCheckout() {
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
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (val) => setState(() => _searchQuery = val.trim().toLowerCase()),
                        decoration: InputDecoration(
                          hintText: 'Search menu items...',
                          hintStyle: GoogleFonts.inter(fontSize: 13, color: AppTheme.muted),
                          prefixIcon: const Icon(Icons.search, size: 18, color: AppTheme.muted),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear, size: 16),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() => _searchQuery = '');
                                  },
                                )
                              : null,
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide(color: AppTheme.border.withValues(alpha: 0.5)),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_categories.length > 1 && _searchQuery.isEmpty)
                    SliverPersistentHeader(
                      pinned: true,
                      delegate: _CategoryTabHeaderDelegate(
                        categories: _categories,
                        selectedCategory: _selectedCategory,
                        onSelect: (cat) {
                          HapticFeedback.selectionClick();
                          setState(() => _selectedCategory = cat);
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
    final bannerUrl = merchant?.bannerUrl;
    return SliverAppBar(
      expandedHeight: 200,
      pinned: true,
      backgroundColor: AppTheme.surface,
      leading: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(8.0),
          child: Material(
            color: Colors.white.withValues(alpha: 0.9),
            shape: const CircleBorder(),
            child: IconButton(
              icon: const Icon(Icons.arrow_back_rounded, size: 20),
              color: AppTheme.text,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
        ),
      ),
      flexibleSpace: FlexibleSpaceBar(
        background: Stack(
          fit: StackFit.expand,
          children: [
            if (bannerUrl != null && bannerUrl.isNotEmpty)
              CachedNetworkImage(
                imageUrl: bannerUrl,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) => _bannerPlaceholder(),
              )
            else
              _bannerPlaceholder(),
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.3),
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.6),
                  ],
                  stops: const [0.0, 0.5, 1.0],
                ),
              ),
            ),
            if (merchant?.logoUrl != null && merchant!.logoUrl!.isNotEmpty)
              Positioned(
                bottom: 16,
                left: 16,
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: AppTheme.shadowMd,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: CachedNetworkImage(
                      imageUrl: merchant.logoUrl!,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => const Icon(
                        Icons.storefront_rounded,
                        color: AppTheme.primary,
                        size: 28,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMerchantHeaderCard(Merchant? merchant) {
    final name = merchant?.businessName ?? 'Merchant';
    final category = merchant?.categoryName ?? '';
    final address = merchant?.address ?? '';
    final rating = merchant?.rating ?? 4.5;
    final totalRatings = merchant?.reviewCount ?? 0;
    final isOpen = merchant?.isOpen ?? true;

    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  style: GoogleFonts.inter(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.text,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isOpen
                      ? AppTheme.success.withValues(alpha: 0.12)
                      : AppTheme.error.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  isOpen ? 'Open Now' : 'Closed',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isOpen ? AppTheme.success : AppTheme.error,
                  ),
                ),
              ),
            ],
          ),
          if (category.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              category,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: AppTheme.muted,
              ),
            ),
          ],
          if (address.isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                const Icon(Icons.location_on_outlined,
                    size: 14, color: AppTheme.muted),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    address,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: AppTheme.muted,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          const Divider(height: 1, color: AppTheme.borderLight),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _StatItem(
                icon: Icons.star_rounded,
                iconColor: AppTheme.warning,
                value: rating.toStringAsFixed(1),
                label: '$totalRatings ratings',
              ),
              const _StatDivider(),
              _StatItem(
                icon: Icons.access_time_rounded,
                iconColor: AppTheme.primary,
                value: '20-30',
                label: 'mins prep',
              ),
              const _StatDivider(),
              const _StatItem(
                icon: Icons.delivery_dining_rounded,
                iconColor: AppTheme.accent,
                value: 'Caplog',
                label: 'delivery',
              ),
            ],
          ),
          if (!isOpen) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.error.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(AppTheme.rSm),
                border: Border.all(color: AppTheme.error.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline_rounded, size: 16, color: AppTheme.error),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'This store is currently closed. Items cannot be added to cart.',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.error,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMenuBody(CartNotifier cart) {
    if (_menu.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.restaurant_menu_rounded, size: 48, color: AppTheme.muted),
              const SizedBox(height: 12),
              Text(
                'No menu items available',
                style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      );
    }

    // Filter by search query if active
    if (_searchQuery.isNotEmpty) {
      final matches = _menu.where((item) {
        final nameMatch = item.name.toLowerCase().contains(_searchQuery);
        final descMatch = item.description?.toLowerCase().contains(_searchQuery) ?? false;
        final catMatch = item.category?.toLowerCase().contains(_searchQuery) ?? false;
        bool attrMatch = false;
        if (item.metadata != null && item.metadata!['attributes'] is Map) {
          attrMatch = (item.metadata!['attributes'] as Map).values.any(
                (v) => v.toString().toLowerCase().contains(_searchQuery),
              );
        }
        return nameMatch || descMatch || catMatch || attrMatch;
      }).toList();

      if (matches.isEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.search_off_rounded, size: 48, color: AppTheme.muted),
                const SizedBox(height: 12),
                Text(
                  'No items found',
                  style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  'Try searching for a different item name or description',
                  style: GoogleFonts.inter(fontSize: 12, color: AppTheme.muted),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        );
      }

      return ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
        itemCount: matches.length,
        itemBuilder: (ctx, i) => _buildMenuItemCard(matches[i], cart),
      );
    }

    return _buildCategorySection(cart);
  }

  Widget _buildCategorySection(CartNotifier cart) {
    final categoriesToDisplay = _selectedCategory == 'All'
        ? _groupedMenu.keys.toList()
        : [_selectedCategory];

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
      itemCount: categoriesToDisplay.length,
      itemBuilder: (context, catIdx) {
        final catName = categoriesToDisplay[catIdx];
        final rawItems = _groupedMenu[catName] ?? [];
        if (rawItems.isEmpty) return const SizedBox.shrink();

        final items = List<MenuItem>.from(rawItems);
        // Sort: available items first, sold out items at the end
        items.sort((a, b) {
          final aSoldOut = !a.isAvailable || (a.trackStock && a.stockLeft != null && a.stockLeft == 0);
          final bSoldOut = !b.isAvailable || (b.trackStock && b.stockLeft != null && b.stockLeft == 0);
          if (aSoldOut == bSoldOut) return 0;
          return aSoldOut ? 1 : -1;
        });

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
    final qty = cart.quantityOfItem(item.id);
    final isOpen = _merchant?.isOpen ?? true;
    final isSoldOut = !item.isAvailable || (item.trackStock && item.stockLeft != null && item.stockLeft == 0);
    final priceStr = (item.hasOptions && item.fromPrice != null && item.fromPrice! < item.price)
        ? 'from ${formatNaira(item.fromPrice!)}'
        : formatNaira(item.price);

    return Opacity(
      opacity: isSoldOut ? 0.55 : 1.0,
      child: Container(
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
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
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
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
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
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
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
                        if (item.description != null && item.description!.isNotEmpty) ...[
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
                        Row(
                          children: [
                            Text(
                              priceStr,
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                                color: AppTheme.primary,
                              ),
                            ),
                            if (item.hasOptions) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppTheme.primarySoft,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  'Customisable',
                                  style: GoogleFonts.inter(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.primary,
                                  ),
                                ),
                              ),
                            ],
                          ],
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
                              SizedBox(
                                width: 44,
                                height: 44,
                                child: IconButton(
                                  padding: EdgeInsets.zero,
                                  icon: const Icon(Icons.remove, size: 16, color: Colors.white),
                                  onPressed: isOpen
                                      ? () {
                                          if (item.hasOptions) {
                                            _showItemLinesSheet(item);
                                          } else {
                                            cart.removeItem(item.id);
                                          }
                                        }
                                      : null,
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
                              SizedBox(
                                width: 44,
                                height: 44,
                                child: IconButton(
                                  padding: EdgeInsets.zero,
                                  icon: const Icon(Icons.add, size: 16, color: Colors.white),
                                  onPressed: (isOpen && !isSoldOut)
                                      ? () {
                                          if (item.hasOptions) {
                                            _showItemDetailSheet(item);
                                          } else {
                                            _handleAddToCart(item);
                                          }
                                        }
                                      : null,
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        ElevatedButton(
                          onPressed: (isOpen && !isSoldOut)
                              ? () => _handleAddToCart(item)
                              : null,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.primary,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            minimumSize: const Size(64, 44),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(20),
                            ),
                          ),
                          child: Text(
                            !isOpen
                                ? 'Closed'
                                : isSoldOut
                                    ? 'Sold out'
                                    : 'ADD',
                            style: GoogleFonts.inter(
                              fontSize: 12,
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
      ),
    );
  }

  Widget _itemPlaceholder() {
    return Container(
      width: 80,
      height: 72,
      decoration: BoxDecoration(
        color: AppTheme.surfaceVariant,
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Icon(Icons.restaurant_rounded, color: AppTheme.muted, size: 32),
    );
  }

  Widget _bannerPlaceholder() {
    return Container(
      color: AppTheme.primary.withValues(alpha: 0.8),
      child: const Center(
        child: Icon(Icons.storefront_rounded, size: 64, color: Colors.white24),
      ),
    );
  }
}

class _CategoryTabHeaderDelegate extends SliverPersistentHeaderDelegate {
  final List<String> categories;
  final String selectedCategory;
  final ValueChanged<String> onSelect;

  const _CategoryTabHeaderDelegate({
    required this.categories,
    required this.selectedCategory,
    required this.onSelect,
  });

  @override
  double get minExtent => 48;

  @override
  double get maxExtent => 48;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return Container(
      color: AppTheme.bg,
      alignment: Alignment.centerLeft,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        itemCount: categories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final cat = categories[index];
          final isSelected = cat == selectedCategory;

          return GestureDetector(
            onTap: () => onSelect(cat),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeInOut,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isSelected ? AppTheme.primary : Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isSelected ? AppTheme.primary : AppTheme.borderLight,
                  width: 1,
                ),
                boxShadow: isSelected
                    ? [
                        BoxShadow(
                          color: AppTheme.primary.withValues(alpha: 0.25),
                          blurRadius: 4,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : null,
              ),
              child: Text(
                cat,
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? Colors.white : AppTheme.textSecondary,
                ),
              ),
            ),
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

class _StatDivider extends StatelessWidget {
  const _StatDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 28,
      color: AppTheme.borderLight,
    );
  }
}
