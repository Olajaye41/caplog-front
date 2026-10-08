import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/utils/error_message.dart';
import 'package:core/models/menu_item.dart';
import 'package:core/utils/money.dart';

import '../api_config.dart';
import '../services/passenger_badge_store.dart';
import '../providers/cart_notifier.dart';

class PassengerRideHistoryScreen extends StatefulWidget {
  const PassengerRideHistoryScreen({super.key, this.apiClient});

  final ApiClient? apiClient;

  @override
  State<PassengerRideHistoryScreen> createState() =>
      _PassengerRideHistoryScreenState();
}

enum _HistoryFilter { all, completed, cancelled }

class _HistoryEntry {
  _HistoryEntry({
    required this.id,
    required this.type, // 'ride' | 'merchant_order'
    required this.status,
    required this.fromLabel,
    required this.toLabel,
    required this.total,
    required this.createdAt,
    this.driverName,
    this.merchantName,
    this.merchantId,
    this.items = const [],
    this.raw = const {},
  });

  final int id;
  final String type;
  final String status;
  final String fromLabel;
  final String toLabel;
  final double total;
  final DateTime createdAt;
  final String? driverName;
  final String? merchantName;
  final int? merchantId;
  final List<Map<String, dynamic>> items;
  final Map<String, dynamic> raw;

  bool get isMerchantOrder => type == 'merchant_order';

  static _HistoryEntry fromRide(Map<String, dynamic> r) {
    double parseAmount(dynamic v) {
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v) ?? 0;
      return 0;
    }

    final createdAt = DateTime.tryParse(r['created_at']?.toString() ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0);
    return _HistoryEntry(
      id: r['id'] is int ? r['id'] : int.tryParse(r['id'].toString()) ?? 0,
      type: 'ride',
      status: (r['status'] ?? 'pending').toString(),
      fromLabel: (r['pickup_address'] ?? 'Unknown pickup').toString(),
      toLabel: (r['dropoff_address'] ?? 'Unknown destination').toString(),
      total: parseAmount(r['total']),
      createdAt: createdAt,
      driverName: r['driver_name']?.toString(),
      raw: r,
    );
  }

  static _HistoryEntry fromMerchantOrder(Map<String, dynamic> o) {
    double parseAmount(dynamic v) {
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v) ?? 0;
      return 0;
    }

    final createdAt = DateTime.tryParse(o['created_at']?.toString() ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0);
    final rawItems = o['items'] as List? ?? [];
    final itemsList = rawItems
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();

    return _HistoryEntry(
      id: o['id'] is int ? o['id'] : int.tryParse(o['id'].toString()) ?? 0,
      type: 'merchant_order',
      status: (o['status'] ?? 'pending').toString(),
      fromLabel: (o['merchant_name'] ?? 'Merchant').toString(),
      toLabel: (o['delivery_address'] ?? 'Your location').toString(),
      total: parseAmount(o['total']),
      createdAt: createdAt,
      merchantName: o['merchant_name']?.toString(),
      merchantId: o['merchant_id'] is int
          ? o['merchant_id']
          : int.tryParse(o['merchant_id']?.toString() ?? ''),
      items: itemsList,
      raw: o,
    );
  }
}

class _PassengerRideHistoryScreenState extends State<PassengerRideHistoryScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  bool _loading = true;
  String? _error;
  List<_HistoryEntry> _rideEntries = const [];
  List<_HistoryEntry> _orderEntries = const [];
  _HistoryFilter _filter = _HistoryFilter.all;
  bool _initialTabApplied = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialTabApplied) return;
    _initialTabApplied = true;
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map && args['tab'] == 'orders') {
      _tabController.index = 1;
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final token = context.read<AuthStore>().token;
    if (token == null) {
      setState(() {
        _loading = false;
        _error = 'Please login to see activity.';
      });
      context.read<PassengerBadgeStore>().setPendingTrips(0);
      return;
    }
    final api =
        widget.apiClient ?? ApiClient(baseUrl: apiBase, authToken: token);
    List<_HistoryEntry>? rides;
    List<_HistoryEntry>? orders;
    Object? rideError;
    Object? orderError;

    await Future.wait<void>([
      () async {
        try {
          rides = await _fetchRideEntries(api);
        } catch (error) {
          rideError = error;
        }
      }(),
      () async {
        try {
          orders = await _fetchOrderEntries(api);
        } catch (error) {
          orderError = error;
        }
      }(),
    ]);

    final nextRides = rides ?? _rideEntries;
    final nextOrders = orders ?? _orderEntries;

    final pendingCount = nextRides.where((entry) {
      final status = entry.status.toLowerCase();
      return status != 'completed' && status != 'cancelled';
    }).length;

    final error = rideError ?? orderError;
    final isPartial = error != null && (rideError == null || orderError == null);

    if (!mounted) return;
    setState(() {
      _rideEntries = nextRides;
      _orderEntries = nextOrders;
      _loading = false;
      _error = error == null
          ? null
          : '${isPartial ? 'Some history could not be refreshed. ' : ''}'
              '${userFacingError(error)}';
    });
    context.read<PassengerBadgeStore>().setPendingTrips(pendingCount);
  }

  Future<List<_HistoryEntry>> _fetchRideEntries(ApiClient api) async {
    final response = await api.get('/rides/history');
    final entries = <_HistoryEntry>[];
    if (response is Map && response['rides'] is List) {
      for (final item in response['rides'] as List) {
        if (item is Map) {
          entries.add(_HistoryEntry.fromRide(
            item.map((key, value) => MapEntry(key.toString(), value)),
          ));
        }
      }
    }
    return entries;
  }

  Future<List<_HistoryEntry>> _fetchOrderEntries(ApiClient api) async {
    final response = await api.get('/merchant-orders?per_page=50');
    final entries = <_HistoryEntry>[];
    if (response is Map) {
      final orderList = response['orders'] ??
          response['data'] ??
          (response['order'] != null ? [response['order']] : null);
      if (orderList is List) {
        for (final item in orderList) {
          if (item is Map) {
            entries.add(_HistoryEntry.fromMerchantOrder(
              item.map((key, value) => MapEntry(key.toString(), value)),
            ));
          }
        }
      }
    }
    return entries;
  }

  List<_HistoryEntry> _filterList(List<_HistoryEntry> source) {
    if (_filter == _HistoryFilter.all) return source;
    return source.where((e) {
      final s = e.status.toLowerCase();
      if (_filter == _HistoryFilter.completed) {
        return s == 'completed' || s == 'delivered';
      }
      if (_filter == _HistoryFilter.cancelled) {
        return s == 'cancelled' || s == 'declined';
      }
      return true;
    }).toList();
  }

  void _handleRideTap(_HistoryEntry e) {
    final status = e.status.trim().toLowerCase();
    if (status == 'completed' ||
        status == 'cancelled' ||
        status == 'canceled' ||
        status == 'declined' ||
        status == 'failed') {
      Navigator.pushNamed(context, '/ride-detail', arguments: {'ride': e.raw});
    } else if (status == 'requested' || status == 'pending') {
      Navigator.pushNamed(context, '/ride-select', arguments: {'ride': e.raw});
    } else {
      Navigator.pushNamed(context, '/live-tracking', arguments: {'ride': e.raw});
    }
  }

  void _handleOrderTap(_HistoryEntry e) {
    final status = e.status.trim().toLowerCase();
    if (status == 'delivered' || status == 'cancelled') {
      _showReceipt(e);
    } else {
      Navigator.pushNamed(context, '/order-tracking', arguments: e.id);
    }
  }

  Future<void> _handleReorder(_HistoryEntry e) async {
    final cart = context.read<CartNotifier>();
    final merchantName = e.merchantName ?? 'Merchant';
    final merchantId = e.merchantId ?? 0;

    final token = context.read<AuthStore>().token;
    final api = widget.apiClient ?? ApiClient(baseUrl: apiBase, authToken: token);

    try {
      final res = await api.post('/merchant-orders/${e.id}/reorder', {});
      if (res is Map && res['valid'] is List) {
        final rawValid = res['valid'] as List;
        final validItems = <CartItem>[];
        for (final itemMap in rawValid) {
          if (itemMap is Map) {
            final mi = MenuItem(
              id: itemMap['id'] ?? itemMap['menu_item_id'] ?? 0,
              merchantId: merchantId,
              name: itemMap['name']?.toString() ?? 'Item',
              price: double.tryParse(itemMap['price']?.toString() ??
                      itemMap['current_price']?.toString() ??
                      '0') ??
                  0.0,
              imageUrl: itemMap['image_url']?.toString(),
              category: itemMap['category']?.toString(),
              isAvailable: true,
            );
            final qty = itemMap['quantity'] is int
                ? itemMap['quantity'] as int
                : (int.tryParse(itemMap['quantity']?.toString() ?? '1') ?? 1);
            validItems.add(CartItem(menuItem: mi, quantity: qty));
          }
        }

        if (validItems.isNotEmpty && mounted) {
          cart.preloadFromReorder(merchantId, merchantName, validItems);
          final unavail = res['unavailable'] as List? ?? [];
          final msg = unavail.isNotEmpty
              ? 'Reordered available items (${unavail.length} item unavailable)'
              : 'Items from $merchantName added to cart!';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(msg), backgroundColor: AppTheme.primary),
          );
          Navigator.pushNamed(
            context,
            '/merchant',
            arguments: {
              'id': merchantId,
              'business_name': merchantName,
            },
          );
          return;
        }
      }
    } catch (_) {
      // Fall back to client-side preload if offline
    }

    if (e.items.isNotEmpty) {
      final validItems = <CartItem>[];
      for (final itemMap in e.items) {
        final mi = MenuItem(
          id: itemMap['menu_item_id'] ?? itemMap['id'] ?? 0,
          merchantId: merchantId,
          name: itemMap['name']?.toString() ?? 'Item',
          price: double.tryParse(itemMap['price']?.toString() ?? '0') ?? 0.0,
          isAvailable: true,
        );
        final qty = itemMap['quantity'] is int
            ? itemMap['quantity'] as int
            : (int.tryParse(itemMap['quantity']?.toString() ?? '1') ?? 1);
        validItems.add(CartItem(menuItem: mi, quantity: qty));
      }

      cart.preloadFromReorder(merchantId, merchantName, validItems);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Items from $merchantName added to cart!'),
            backgroundColor: AppTheme.primary,
          ),
        );
        Navigator.pushNamed(
          context,
          '/merchant',
          arguments: {
            'id': merchantId,
            'business_name': merchantName,
          },
        );
      }
    } else {
      if (mounted) {
        Navigator.pushNamed(
          context,
          '/merchant',
          arguments: merchantId,
        );
      }
    }
  }

  void _showReceipt(_HistoryEntry e) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ReceiptSheet(entry: e),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filteredRides = _filterList(_rideEntries);
    final filteredOrders = _filterList(_orderEntries);

    return ResponsiveScaffold(
      body: Column(
        children: [
          PremiumHeader(
            title: 'Activity',
            subtitle: 'Review past trips and marketplace orders',
            onBack: Navigator.canPop(context) ? () => Navigator.maybePop(context) : null,
            bottom: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 800),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(24),
                  ),
              child: TabBar(
                controller: _tabController,
                indicator: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                ),
                indicatorSize: TabBarIndicatorSize.tab,
                labelColor: AppTheme.primary,
                unselectedLabelColor: Colors.white,
                labelStyle: GoogleFonts.inter(
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
                unselectedLabelStyle: GoogleFonts.inter(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
                dividerColor: Colors.transparent,
                tabs: const [
                  Tab(text: 'Deliveries'),
                  Tab(text: 'Orders'),
                ],
              ),
            ),
          ),
        ),
      ),
      if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: NetworkErrorNotice(
                message: _error!,
                onRetry: _load,
                onSignIn: isAuthError(_error)
                    ? () => Navigator.pushNamed(context, '/login')
                    : null,
              ),
            ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 800),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: _HistoryFilterChips(
                  selected: _filter,
                  onChanged: (v) => setState(() => _filter = v ?? _filter),
                ),
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 800),
                child: _loading && _rideEntries.isEmpty && _orderEntries.isEmpty
                    ? const Center(child: ShimmerLoader(height: 200))
                    : TabBarView(
                        controller: _tabController,
                        children: [
                          _buildTripsTab(filteredRides),
                          _buildOrdersTab(filteredOrders),
                        ],
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTripsTab(List<_HistoryEntry> rides) {
    return RefreshIndicator(
      onRefresh: _load,
      color: AppTheme.primary,
      child: rides.isEmpty
          ? _buildEmptyState('No deliveries found', 'Your completed deliveries will show here.')
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
              itemCount: rides.length,
              itemBuilder: (context, i) {
                final e = rides[i];
                return _RideCard(entry: e, onTap: () => _handleRideTap(e));
              },
            ),
    );
  }

  Widget _buildOrdersTab(List<_HistoryEntry> orders) {
    return RefreshIndicator(
      onRefresh: _load,
      color: AppTheme.primary,
      child: orders.isEmpty
          ? _buildEmptyState('No orders found', 'Your marketplace orders will appear here.')
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
              itemCount: orders.length,
              itemBuilder: (context, i) {
                final e = orders[i];
                return _OrderCard(
                  entry: e,
                  onTap: () => _handleOrderTap(e),
                  onReorder: () => _handleReorder(e),
                  onReceipt: () => _showReceipt(e),
                );
              },
            ),
    );
  }

  Widget _buildEmptyState(String title, String subtitle) {
    return ListView(
      children: [
        const SizedBox(height: 60),
        Center(
          child: Column(
            children: [
              Icon(
                Icons.history_toggle_off_rounded,
                size: 64,
                color: AppTheme.muted.withValues(alpha: 0.3),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w700,
                  fontSize: 17,
                  color: AppTheme.muted,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                style: GoogleFonts.inter(
                  color: AppTheme.muted,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HistoryFilterChips extends StatelessWidget {
  final _HistoryFilter selected;
  final ValueChanged<_HistoryFilter?> onChanged;

  const _HistoryFilterChips({
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: _HistoryFilter.values.map((f) {
        final isSelected = selected == f;
        final label = f == _HistoryFilter.all
            ? 'All'
            : (f == _HistoryFilter.completed ? 'Completed' : 'Cancelled');

        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: ChoiceChip(
              label: Center(
                child: Text(
                  label,
                  style: GoogleFonts.inter(
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                    fontSize: 12,
                    color: isSelected ? Colors.white : AppTheme.text,
                  ),
                ),
              ),
              selected: isSelected,
              selectedColor: AppTheme.primary,
              backgroundColor: Colors.white,
              side: BorderSide(
                color: isSelected ? AppTheme.primary : AppTheme.borderLight,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              onSelected: (_) => onChanged(f),
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _RideCard extends StatelessWidget {
  final _HistoryEntry entry;
  final VoidCallback onTap;

  const _RideCard({required this.entry, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final statusColor = entry.status.toLowerCase() == 'completed'
        ? AppTheme.primary
        : (entry.status.toLowerCase() == 'cancelled'
            ? AppTheme.error
            : AppTheme.accent);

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
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTheme.rMd),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.directions_car_rounded,
                            color: AppTheme.primary, size: 20),
                        const SizedBox(width: 8),
                        Text(
                          'Delivery #${entry.id}',
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                            color: AppTheme.text,
                          ),
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        entry.status.toUpperCase(),
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: statusColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.circle, color: AppTheme.primary, size: 10),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        entry.fromLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(fontSize: 12),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.square, color: AppTheme.accent, size: 10),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        entry.toLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(fontSize: 12),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Divider(height: 1),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      DateFormat('MMM d, yyyy • h:mm a').format(entry.createdAt),
                      style: GoogleFonts.inter(
                          fontSize: 11, color: AppTheme.muted),
                    ),
                    Text(
                      formatNaira(entry.total),
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        color: AppTheme.primary,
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
}

class _OrderCard extends StatelessWidget {
  final _HistoryEntry entry;
  final VoidCallback onTap;
  final VoidCallback onReorder;
  final VoidCallback onReceipt;

  const _OrderCard({
    required this.entry,
    required this.onTap,
    required this.onReorder,
    required this.onReceipt,
  });

  @override
  Widget build(BuildContext context) {
    final status = entry.status.toLowerCase();
    final isDelivered = status == 'delivered';
    final isCancelled = status == 'cancelled' || status == 'declined';
    final statusColor = isDelivered
        ? AppTheme.primary
        : (isCancelled ? AppTheme.error : AppTheme.accent);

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
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTheme.rMd),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.storefront_rounded,
                            color: AppTheme.primary, size: 20),
                        const SizedBox(width: 8),
                        Text(
                          entry.merchantName ?? 'Vendor Order',
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                            color: AppTheme.text,
                          ),
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        entry.status.toUpperCase(),
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: statusColor,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  entry.items.isNotEmpty
                      ? entry.items.map((i) {
                          final q = i['quantity'] ?? 1;
                          final name = i['name'] ?? 'Item';
                          final opts = (i['options_summary'] ?? '').toString();
                          return opts.isNotEmpty ? '$q' 'x $name ($opts)' : '$q' 'x $name';
                        }).join(', ')
                      : 'Order #${entry.id}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: AppTheme.muted,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(Icons.location_on_outlined,
                        size: 14, color: AppTheme.muted),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        entry.toLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                            fontSize: 11, color: AppTheme.muted),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Divider(height: 1),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      formatNaira(entry.total),
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                        color: AppTheme.primary,
                      ),
                    ),
                    Row(
                      children: [
                        TextButton(
                          onPressed: onReceipt,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            minimumSize: const Size(50, 24),
                          ),
                          child: const Text('Receipt'),
                        ),
                        const SizedBox(width: 6),
                        ElevatedButton.icon(
                          onPressed: onReorder,
                          icon: const Icon(Icons.replay_rounded, size: 14),
                          label: const Text('Reorder'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                            minimumSize: const Size(60, 28),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                      ],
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
}

class _ReceiptSheet extends StatelessWidget {
  final _HistoryEntry entry;

  const _ReceiptSheet({required this.entry});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppTheme.rXl)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SheetHandle(),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Receipt #${entry.id}',
                style: GoogleFonts.inter(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.text,
                ),
              ),
              Text(
                DateFormat('MMM d, yyyy').format(entry.createdAt),
                style: GoogleFonts.inter(fontSize: 12, color: AppTheme.muted),
              ),
            ],
          ),
          const SizedBox(height: 16),
          LabeledValue(
            label: 'Vendor',
            value: entry.merchantName ?? entry.fromLabel,
          ),
          const SizedBox(height: 8),
          LabeledValue(label: 'Delivery Address', value: entry.toLabel),
          const SizedBox(height: 8),
          LabeledValue(label: 'Status', value: entry.status.toUpperCase()),
          if (entry.items.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 12),
            Text(
              'Items',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 8),
            ...entry.items.map(
              (it) {
                final opts = (it['options_summary'] ?? '').toString();
                final notes = (it['notes'] ?? '').toString();
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${it['quantity'] ?? 1}x ${it['name'] ?? 'Item'}',
                              style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w500),
                            ),
                            if (opts.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  opts,
                                  style: GoogleFonts.inter(fontSize: 11, color: AppTheme.muted),
                                ),
                              ),
                            if (notes.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  'Note: $notes',
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    fontStyle: FontStyle.italic,
                                    color: AppTheme.muted,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Text(
                        '₦${it['price'] ?? ''}',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Total Paid',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
              Text(
                formatNaira(entry.total),
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w900,
                  fontSize: 18,
                  color: AppTheme.primary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
