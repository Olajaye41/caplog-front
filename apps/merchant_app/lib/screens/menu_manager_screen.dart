import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/api_client.dart';
import 'package:core/models/menu_item.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:google_fonts/google_fonts.dart';
import '../api_config.dart';
import 'package:core/auth_store.dart';

class MenuManagerScreen extends StatefulWidget {
  const MenuManagerScreen({super.key});

  @override
  State<MenuManagerScreen> createState() => _MenuManagerScreenState();
}

class _MenuManagerScreenState extends State<MenuManagerScreen> {
  List<MenuItem> _items = [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _fetchMenu();
  }

  Future<void> _fetchMenu() async {
    setState(() => _loading = true);
    try {
      final token = context.read<AuthStore>().token;
      if (token == null) return;
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      final response = await api.get('/merchant/menu');
      setState(() {
        _items = (response['menu'] as List)
            .map((j) => MenuItem.fromJson(j))
            .toList();
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load menu: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      setState(() => _loading = false);
    }
  }

  Future<void> _toggleItem(int id, bool available) async {
    try {
      final token = context.read<AuthStore>().token;
      if (token == null) return;
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      await api.post('/merchant/menu/$id/toggle', {'is_available': available});
      if (!mounted) return;
      final index = _items.indexWhere((i) => i.id == id);
      if (index == -1) return;
      final old = _items[index];
      setState(() {
        _items[index] = MenuItem(
          id: old.id,
          merchantId: old.merchantId,
          name: old.name,
          description: old.description,
          price: old.price,
          imageUrl: old.imageUrl,
          isAvailable: available,
          category: old.category,
          metadata: old.metadata,
          merchantName: old.merchantName,
          merchantCategory: old.merchantCategory,
        );
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${old.name} ${available ? 'enabled' : 'disabled'}'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final Map<String, List<MenuItem>> grouped = {};
    for (var item in _items) {
      final cat = item.category ?? 'Uncategorized';
      grouped.putIfAbsent(cat, () => []).add(item);
    }

    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: Column(
        children: [
          PremiumHeader(
            title: 'Menu Manager',
            subtitle: 'Manage your items and availability',
            onBack: () => Navigator.pop(context),
            actions: [
              IconButton(
                tooltip: 'Bulk Add Items',
                onPressed: () async {
                  final res =
                      await Navigator.pushNamed(context, '/bulk-menu-items');
                  if (res == true || mounted) {
                    _fetchMenu();
                  }
                },
                icon:
                    const Icon(Icons.playlist_add_rounded, color: Colors.white),
              ),
              IconButton(
                tooltip: 'Refresh Menu',
                onPressed: _fetchMenu,
                icon: const Icon(Icons.refresh_rounded, color: Colors.white),
              ),
            ],
          ),
          Expanded(
            child: Stack(
              children: [
                _loading
                    ? const Center(child: ShimmerLoader(height: 200))
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(20, 24, 20, 100),
                        itemCount: _items.length,
                        itemBuilder: (context, index) {
                          final item = _items[index];
                          final isFirstInCategory = index == 0 ||
                              _items[index - 1].category != item.category;

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (isFirstInCategory) ...[
                                if (index > 0) const SizedBox(height: 32),
                                Text(
                                  (item.category ?? 'Uncategorized')
                                      .toUpperCase(),
                                  style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                    color: AppTheme.muted,
                                    letterSpacing: 1.1,
                                  ),
                                ),
                                const SizedBox(height: 16),
                              ],
                              SlideUpItem(
                                index: index,
                                child: _MenuItemCard(
                                  item: item,
                                  onToggle: (val) => _toggleItem(item.id, val),
                                  onEdit: () async {
                                    await Navigator.pushNamed(
                                        context, '/menu-item-form',
                                        arguments: item);
                                    _fetchMenu();
                                  },
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],
                          );
                        },
                      ),
                Positioned(
                  right: 20,
                  bottom: 20,
                  child: FloatingActionButton.extended(
                    onPressed: _showAddItemOptions,
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.white,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Add Item',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ),
        ],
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
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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
                    child: const Icon(Icons.add_photo_alternate_rounded,
                        color: AppTheme.primary),
                  ),
                  title: Text(
                    'Single Item',
                    style: GoogleFonts.inter(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'Add one item with custom photo and detailed description',
                    style:
                        GoogleFonts.inter(fontSize: 12, color: AppTheme.muted),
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
                    child: const Icon(Icons.playlist_add_rounded,
                        color: AppTheme.accent),
                  ),
                  title: Text(
                    'Bulk Add Items',
                    style: GoogleFonts.inter(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'Quickly add multiple items or paste text/CSV list',
                    style:
                        GoogleFonts.inter(fontSize: 12, color: AppTheme.muted),
                  ),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final res =
                        await Navigator.pushNamed(context, '/bulk-menu-items');
                    if (res == true || mounted) {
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

  const _MenuItemCard(
      {required this.item, required this.onToggle, required this.onEdit});

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      onTap: onEdit,
      child: Row(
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
                        width: 70, height: 70, radius: AppTheme.rMd))
                : Container(
                    width: 70,
                    height: 70,
                    color: AppTheme.surfaceVariant,
                    child: const Icon(Icons.restaurant_rounded,
                        color: AppTheme.muted)),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.name,
                    style: GoogleFonts.inter(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                        letterSpacing: -0.2)),
                const SizedBox(height: 4),
                Text('₦${item.price.toStringAsFixed(0)}',
                    style: GoogleFonts.inter(
                        color: AppTheme.primary,
                        fontWeight: FontWeight.w800,
                        fontSize: 15)),
              ],
            ),
          ),
          Column(
            children: [
              Switch(
                value: item.isAvailable,
                onChanged: onToggle,
                activeThumbColor: AppTheme.success,
              ),
              Text(
                item.isAvailable ? 'Available' : 'Hidden',
                style: GoogleFonts.inter(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color:
                        item.isAvailable ? AppTheme.success : AppTheme.muted),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
