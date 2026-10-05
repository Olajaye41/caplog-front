import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/api_client.dart';
import 'package:core/models/menu_item.dart';
import 'package:core/models/menu_item_option.dart';
import 'package:core/utils/money.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:google_fonts/google_fonts.dart';
import '../api_config.dart';
import 'package:core/auth_store.dart';
import 'package:core/user_message.dart';

class MenuManagerScreen extends StatefulWidget {
  final ApiClient? apiClient;
  const MenuManagerScreen({super.key, this.apiClient});

  @override
  State<MenuManagerScreen> createState() => _MenuManagerScreenState();
}

class _MenuManagerScreenState extends State<MenuManagerScreen> {
  List<MenuItem> _items = [];
  List<MenuItem> _archivedItems = [];
  bool _loading = false;
  String _selectedFilter = 'all'; // 'all', 'needs_attention', 'low_stock', 'archived'
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _fetchMenu();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  ApiClient _getApiClient() {
    if (widget.apiClient != null) return widget.apiClient!;
    final token = context.read<AuthStore>().token ?? '';
    return ApiClient(baseUrl: apiBase, authToken: token);
  }

  Future<void> _fetchMenu() async {
    setState(() => _loading = true);
    try {
      final api = _getApiClient();
      final response = await api.get('/merchant/menu');
      if (!mounted) return;
      setState(() {
        _items = (response['menu'] as List)
            .map((j) => MenuItem.fromJson(j))
            .toList();
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(userMessage(e, fallback: 'Failed to load menu.')),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _fetchArchived() async {
    setState(() => _loading = true);
    try {
      final response = await _getApiClient().get('/merchant/menu?filter=archived');
      if (!mounted) return;
      setState(() {
        _archivedItems = (response['menu'] as List)
            .map((j) => MenuItem.fromJson(j))
            .toList();
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(userMessage(e, fallback: 'Failed to load archived items.')),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refresh() =>
      _selectedFilter == 'archived' ? _fetchArchived() : _fetchMenu();

  Future<void> _restoreItem(MenuItem item) async {
    try {
      await _getApiClient().post('/merchant/menu/${item.id}/restore', {});
      if (!mounted) return;
      setState(() => _archivedItems.removeWhere((i) => i.id == item.id));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${item.name} restored'), duration: const Duration(seconds: 2)),
      );
      _fetchMenu();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(userMessage(e, fallback: 'Failed to restore item.')),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _toggleItem(MenuItem item, bool available) async {
    final index = _items.indexWhere((i) => i.id == item.id);
    if (index == -1) return;

    final old = _items[index];
    // Optimistic local update
    setState(() {
      _items[index] = old.copyWith(isAvailable: available);
    });

    try {
      final api = _getApiClient();
      await api.post('/merchant/menu/${item.id}/toggle', {'is_available': available});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${old.name} ${available ? 'enabled' : 'disabled'}'),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      // Revert optimistic update. Re-locate the item's current index by id
      // instead of reusing the index captured before the request, in case a
      // concurrent _fetchMenu() replaced or reordered _items while it was in flight.
      final currentIndex = _items.indexWhere((i) => i.id == item.id);
      if (currentIndex != -1) {
        setState(() {
          _items[currentIndex] = old;
        });
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(userMessage(e, fallback: 'Failed to update item availability.')),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  List<MenuItem> get _filteredItems {
    final source = _selectedFilter == 'archived' ? _archivedItems : _items;
    return source.where((item) {
      if (_selectedFilter == 'needs_attention' && !item.needsAttention) {
        return false;
      }
      if (_selectedFilter == 'low_stock' && !item.lowStock) {
        return false;
      }
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final nameMatch = item.name.toLowerCase().contains(q);
        final descMatch = item.description?.toLowerCase().contains(q) ?? false;
        final catMatch = item.category?.toLowerCase().contains(q) ?? false;
        if (!nameMatch && !descMatch && !catMatch) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  void _showStockQuickSheet(MenuItem item) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => _StockQuickSheet(
        item: item,
        apiClient: _getApiClient(),
        onStockUpdated: () {
          _fetchMenu();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredItems;

    // Group items by category
    final Map<String, List<MenuItem>> grouped = {};
    for (var item in filtered) {
      final cat = (item.category != null && item.category!.trim().isNotEmpty)
          ? item.category!.trim()
          : 'Uncategorized';
      grouped.putIfAbsent(cat, () => []).add(item);
    }

    final needsAttentionCount = _items.where((i) => i.needsAttention).length;
    final lowStockCount = _items.where((i) => i.lowStock).length;

    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: Column(
        children: [
          PremiumHeader(
            title: 'Menu Manager',
            subtitle: 'Manage your items and availability',
            onBack: Navigator.canPop(context) ? () => Navigator.maybePop(context) : null,
            actions: [
              IconButton(
                tooltip: 'Bulk Add Items',
                onPressed: () async {
                  final res = await Navigator.pushNamed(context, '/bulk-menu-items');
                  if (res == true && mounted) {
                    _fetchMenu();
                  }
                },
                icon: const Icon(Icons.playlist_add_rounded, color: Colors.white),
              ),
              IconButton(
                tooltip: 'Refresh Menu',
                onPressed: _refresh,
                icon: const Icon(Icons.refresh_rounded, color: Colors.white),
              ),
            ],
          ),
          if (_loading && _items.isNotEmpty)
            const LinearProgressIndicator(
              minHeight: 3,
              color: AppTheme.primary,
              backgroundColor: AppTheme.surfaceVariant,
            ),
          // Search Bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 800),
                child: TextField(
                  controller: _searchController,
                  onChanged: (val) => setState(() => _searchQuery = val.trim()),
                  decoration: InputDecoration(
                    hintText: 'Search items or categories...',
                    hintStyle: GoogleFonts.inter(color: AppTheme.muted, fontSize: 14),
                    prefixIcon: const Icon(Icons.search_rounded, color: AppTheme.muted, size: 20),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: AppTheme.surface,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Filter Chips
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 800),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Row(
                  children: [
                    _buildFilterChip('all', 'All (${_items.length})'),
                    const SizedBox(width: 8),
                    _buildFilterChip(
                      'needs_attention',
                      'Needs Attention ($needsAttentionCount)',
                      color: AppTheme.warning,
                    ),
                    const SizedBox(width: 8),
                    _buildFilterChip(
                      'low_stock',
                      'Low Stock ($lowStockCount)',
                      color: Colors.redAccent,
                    ),
                    const SizedBox(width: 8),
                    _buildFilterChip('archived', 'Archived', color: AppTheme.muted),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Stack(
              children: [
                if (_loading && _items.isEmpty)
                  const Center(child: ShimmerLoader(height: 200))
                else if (filtered.isEmpty)
                  _buildEmptyState()
                else
                  RefreshIndicator(
                    onRefresh: _refresh,
                    color: AppTheme.primary,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 800),
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                          itemCount: grouped.keys.length,
                          itemBuilder: (context, catIndex) {
                            final catName = grouped.keys.elementAt(catIndex);
                            final itemsInCat = grouped[catName]!;

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 16, bottom: 8),
                                  child: Row(
                                    children: [
                                      Text(
                                        catName.toUpperCase(),
                                        style: GoogleFonts.inter(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12,
                                          color: AppTheme.muted,
                                          letterSpacing: 1.1,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: AppTheme.surfaceVariant,
                                          borderRadius: BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          '${itemsInCat.length}',
                                          style: GoogleFonts.inter(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: AppTheme.muted,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                ...itemsInCat.map(
                                  (item) => _MenuItemCard(
                                    item: item,
                                    onToggle: (val) => _toggleItem(item, val),
                                    onRestore: _selectedFilter == 'archived'
                                        ? () => _restoreItem(item)
                                        : null,
                                    onEdit: _selectedFilter == 'archived' ? () {} : () async {
                                      await Navigator.pushNamed(
                                        context,
                                        '/menu-item-form',
                                        arguments: item,
                                      );
                                      _fetchMenu();
                                    },
                                    onManageStock: () => _showStockQuickSheet(item),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                  ),
                if (_items.isNotEmpty)
                  Positioned(
                    right: 20,
                    bottom: 20,
                    child: FloatingActionButton.extended(
                      onPressed: _showAddItemOptions,
                      backgroundColor: AppTheme.primary,
                      foregroundColor: Colors.white,
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Add Item', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String filterKey, String label, {Color? color}) {
    final isSelected = _selectedFilter == filterKey;
    return FilterChip(
      selected: isSelected,
      label: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 12,
          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
          color: isSelected ? Colors.white : (color ?? AppTheme.text),
        ),
      ),
      backgroundColor: AppTheme.surface,
      selectedColor: color ?? AppTheme.primary,
      checkmarkColor: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: isSelected ? Colors.transparent : AppTheme.surfaceVariant,
        ),
      ),
      onSelected: (val) {
        setState(() {
          _selectedFilter = filterKey;
        });
        if (filterKey == 'archived') _fetchArchived();
      },
    );
  }

  Widget _buildEmptyState() {
    if (_selectedFilter == 'archived' && _archivedItems.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Text(
            'No archived items. Items you archive appear here so you can restore them.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(fontSize: 13, color: AppTheme.muted),
          ),
        ),
      );
    }
    if (_items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.restaurant_menu_rounded, size: 64, color: AppTheme.muted.withValues(alpha: 0.5)),
              const SizedBox(height: 16),
              Text(
                'No items yet',
                style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                'Add your first item to start receiving orders',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(fontSize: 13, color: AppTheme.muted),
              ),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: _showAddItemOptions,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                icon: const Icon(Icons.add_rounded, size: 20),
                label: const Text('Add your first item', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      );
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_off_rounded, size: 48, color: AppTheme.muted.withValues(alpha: 0.5)),
            const SizedBox(height: 12),
            Text(
              'No items match your filter',
              style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              'Try changing your search query or selected filter',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(fontSize: 12, color: AppTheme.muted),
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: () {
                _searchController.clear();
                setState(() {
                  _searchQuery = '';
                  _selectedFilter = 'all';
                });
              },
              child: const Text('Reset filters'),
            ),
          ],
        ),
      ),
    );
  }

  void _showAddItemOptions() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Text(
                    'Add to Menu',
                    style: GoogleFonts.inter(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.add_photo_alternate_rounded, color: AppTheme.primary),
                  ),
                  title: Text(
                    'Single Item',
                    style: GoogleFonts.inter(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'Add one item with custom photo and detailed description',
                    style: GoogleFonts.inter(fontSize: 12, color: AppTheme.muted),
                  ),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await Navigator.pushNamed(context, '/menu-item-form');
                    _fetchMenu();
                  },
                ),
                const SizedBox(height: 8),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.playlist_add_rounded, color: AppTheme.accent),
                  ),
                  title: Text(
                    'Bulk Add Items',
                    style: GoogleFonts.inter(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'Quickly add multiple items or paste text/CSV list',
                    style: GoogleFonts.inter(fontSize: 12, color: AppTheme.muted),
                  ),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final res = await Navigator.pushNamed(context, '/bulk-menu-items');
                    if (res == true && mounted) {
                      _fetchMenu();
                    }
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _MenuItemCard extends StatelessWidget {
  final MenuItem item;
  final ValueChanged<bool> onToggle;
  final VoidCallback onEdit;
  final VoidCallback onManageStock;

  /// Set when the card shows an archived item: Restore replaces the availability switch.
  final VoidCallback? onRestore;

  const _MenuItemCard({
    required this.item,
    required this.onToggle,
    required this.onEdit,
    required this.onManageStock,
    this.onRestore,
  });

  @override
  Widget build(BuildContext context) {
    final priceStr = (item.fromPrice != null && item.fromPrice! < item.price)
        ? 'from ${formatNaira(item.fromPrice!)}'
        : formatNaira(item.price);

    // With variants the item is only sold out once every combination is; a single sold-out
    // combination must not mark the whole item.
    final isSoldOut = item.trackStock &&
        (item.variants.isEmpty
            ? (item.stockLeft != null && item.stockLeft == 0)
            : item.variants.every((v) => !v.isSellable));
    final archived = onRestore != null;

    return SurfaceCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      onTap: onEdit,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(AppTheme.rMd),
                child: item.imageUrl != null
                    ? CachedNetworkImage(
                        imageUrl: item.imageUrl!,
                        width: 70,
                        height: 70,
                        fit: BoxFit.cover,
                        placeholder: (_, __) => const ShimmerLoader(
                          width: 70,
                          height: 70,
                          radius: AppTheme.rMd,
                        ),
                        errorWidget: (_, __, ___) => Container(
                          width: 70,
                          height: 70,
                          color: AppTheme.surfaceVariant,
                          child: const Icon(Icons.restaurant_rounded, color: AppTheme.muted),
                        ),
                      )
                    : Container(
                        width: 70,
                        height: 70,
                        color: AppTheme.surfaceVariant,
                        child: const Icon(Icons.restaurant_rounded, color: AppTheme.muted),
                      ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        letterSpacing: -0.2,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      priceStr,
                      style: GoogleFonts.inter(
                        color: AppTheme.primary,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
              if (archived)
                TextButton.icon(
                  onPressed: onRestore,
                  icon: const Icon(Icons.unarchive_rounded, size: 16),
                  label: const Text('Restore'),
                )
              else
                Column(
                  children: [
                    Switch.adaptive(
                      value: item.isAvailable,
                      onChanged: onToggle,
                      activeTrackColor: AppTheme.success,
                    ),
                    Text(
                      item.isAvailable ? 'Available' : 'Hidden',
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: item.isAvailable ? AppTheme.success : AppTheme.muted,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 8),
          // Chips & Actions row
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (item.needsAttention && !archived)
                      GestureDetector(
                        onTap: item.needsAttentionReasons.isEmpty
                            ? null
                            : () => showDialog<void>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    title: Text('${item.name} needs attention'),
                                    content: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        for (final reason in item.needsAttentionReasons)
                                          Padding(
                                            padding: const EdgeInsets.only(bottom: 6),
                                            child: Text('• $reason'),
                                          ),
                                      ],
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(ctx),
                                        child: const Text('Close'),
                                      ),
                                    ],
                                  ),
                                ),
                        child: _buildPill('Needs attention', AppTheme.warning, Icons.warning_amber_rounded),
                      ),
                    if (item.hasOptions || item.optionGroups.isNotEmpty)
                      _buildPill(
                        '${item.optionGroups.length} option${item.optionGroups.length == 1 ? '' : 's'}',
                        AppTheme.primary,
                        Icons.tune_rounded,
                      ),
                    if (isSoldOut)
                      _buildPill('Sold out', Colors.red, Icons.block_rounded)
                    else if (item.lowStock)
                      _buildPill(
                        'Low stock${item.stockLeft != null ? ' (${item.stockLeft} left)' : ''}',
                        AppTheme.warning,
                        Icons.inventory_2_outlined,
                      ),
                  ],
                ),
              ),
              if (!archived && (item.trackStock || item.variants.isNotEmpty))
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: TextButton.icon(
                    onPressed: onManageStock,
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.inventory_2_outlined, size: 14, color: AppTheme.primary),
                    label: Text(
                      'Stock',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.primary,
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

  Widget _buildPill(String text, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: color),
          const SizedBox(width: 4),
          Text(
            text,
            style: GoogleFonts.inter(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _StockQuickSheet extends StatefulWidget {
  final MenuItem item;
  final ApiClient apiClient;
  final VoidCallback onStockUpdated;

  const _StockQuickSheet({
    required this.item,
    required this.apiClient,
    required this.onStockUpdated,
  });

  @override
  State<_StockQuickSheet> createState() => _StockQuickSheetState();
}

class _StockQuickSheetState extends State<_StockQuickSheet> {
  int? _selectedVariantId;
  String _type = 'restock'; // 'restock' (add) or 'adjust' (set the count)
  int _quantity = 1;
  final TextEditingController _reasonController = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.item.variants.isNotEmpty) {
      _selectedVariantId = widget.item.variants.first.id;
    }
    _quantity = _defaultQuantity;
  }

  /// Stock currently on hand for what the sheet is pointing at (a variant, or the item itself).
  int get _currentStock {
    final id = _selectedVariantId;
    if (id != null) {
      final variant = widget.item.variants.where((v) => v.id == id).firstOrNull;
      return variant?.stockQuantity ?? 0;
    }
    return widget.item.stockQuantity ?? 0;
  }

  /// "Add" starts at 1; "Set" starts at what is on hand so you edit the real number.
  int get _defaultQuantity => _type == 'restock' ? 1 : _currentStock;

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  String _variantLabel(MenuItemVariant variant) {
    final names = <String>[];
    for (final id in variant.optionIds) {
      for (final g in widget.item.optionGroups) {
        final opt = g.options.where((o) => o.id == id).firstOrNull;
        if (opt != null) {
          names.add(opt.name);
          break;
        }
      }
    }
    if (names.isNotEmpty) return names.join(' / ');
    if (variant.sku != null && variant.sku!.isNotEmpty) return variant.sku!;
    return 'Variant #${variant.id}';
  }

  Future<void> _submitStock() async {
    // The backend applies `quantity` as a change to the balance for both types, so "set the
    // count" has to be sent as the difference from what is on hand.
    final delta = _type == 'restock' ? _quantity : _quantity - _currentStock;
    if (delta == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nothing to change.')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final payload = {
        'variant_id': _selectedVariantId,
        'type': _type,
        'quantity': delta,
        'reason': _reasonController.text.trim().isEmpty ? null : _reasonController.text.trim(),
      };
      await widget.apiClient.post('/merchant/menu/${widget.item.id}/stock', payload);
      if (!mounted) return;
      Navigator.pop(context);
      widget.onStockUpdated();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Stock updated successfully.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(userMessage(e, fallback: 'Failed to update stock.')),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Manage Stock: ${widget.item.name}',
                  style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (widget.item.variants.isNotEmpty) ...[
            Text('Select Variant', style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.muted)),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: AppTheme.surfaceVariant,
                borderRadius: BorderRadius.circular(10),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<int>(
                  value: _selectedVariantId,
                  isExpanded: true,
                  items: widget.item.variants.map((v) {
                    final label = _variantLabel(v);
                    final stock = v.stockQuantity ?? 0;
                    return DropdownMenuItem<int>(
                      value: v.id,
                      child: Text('$label ($stock in stock)'),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setState(() {
                        _selectedVariantId = val;
                        _quantity = _defaultQuantity;
                      });
                    }
                  },
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          Row(
            children: [
              Expanded(
                child: ChoiceChip(
                  label: const Center(child: Text('Restock (+)')),
                  selected: _type == 'restock',
                  selectedColor: AppTheme.primary,
                  labelStyle: TextStyle(
                    color: _type == 'restock' ? Colors.white : AppTheme.text,
                    fontWeight: FontWeight.w700,
                  ),
                  onSelected: (val) {
                    if (val) {
                      setState(() {
                        _type = 'restock';
                        _quantity = _defaultQuantity;
                      });
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ChoiceChip(
                  label: const Center(child: Text('Set Quantity')),
                  selected: _type == 'adjust',
                  selectedColor: AppTheme.primary,
                  labelStyle: TextStyle(
                    color: _type == 'adjust' ? Colors.white : AppTheme.text,
                    fontWeight: FontWeight.w700,
                  ),
                  onSelected: (val) {
                    if (val) {
                      setState(() {
                        _type = 'adjust';
                        _quantity = _defaultQuantity;
                      });
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Currently $_currentStock in stock',
            style: GoogleFonts.inter(fontSize: 12, color: AppTheme.muted),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                _type == 'restock' ? 'Quantity to add:' : 'New stock count:',
                style: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 13),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.remove_circle_outline_rounded),
                onPressed: _quantity > 0 ? () => setState(() => _quantity--) : null,
              ),
              Container(
                width: 50,
                alignment: Alignment.center,
                child: Text(
                  '$_quantity',
                  style: GoogleFonts.inter(fontWeight: FontWeight.w800, fontSize: 16),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.add_circle_outline_rounded),
                onPressed: () => setState(() => _quantity++),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reasonController,
            decoration: InputDecoration(
              hintText: 'Reason (e.g. Shipment received, audit correction)',
              hintStyle: GoogleFonts.inter(fontSize: 12, color: AppTheme.muted),
              filled: true,
              fillColor: AppTheme.surfaceVariant,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: _saving ? null : _submitStock,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: _saving
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : const Text('Update Stock', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }
}
