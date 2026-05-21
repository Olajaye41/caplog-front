import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/theme.dart';
import 'package:core/utils/error_message.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../api_config.dart';
import '../services/passenger_badge_store.dart';
import 'package:core/ui_primitives.dart';

class PassengerRideHistoryScreen extends StatefulWidget {
  const PassengerRideHistoryScreen({super.key});

  @override
  State<PassengerRideHistoryScreen> createState() =>
      _PassengerRideHistoryScreenState();
}

enum _HistoryFilter { all, completed, cancelled }

/// A normalised entry that can represent either a ride or a merchant order.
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
    return _HistoryEntry(
      id: o['id'] is int ? o['id'] : int.tryParse(o['id'].toString()) ?? 0,
      type: 'merchant_order',
      status: (o['status'] ?? 'pending').toString(),
      fromLabel: (o['merchant_name'] ?? 'Merchant').toString(),
      toLabel: (o['delivery_address'] ?? 'Your location').toString(),
      total: parseAmount(o['total']),
      createdAt: createdAt,
      merchantName: o['merchant_name']?.toString(),
      raw: o,
    );
  }
}

class _PassengerRideHistoryScreenState
    extends State<PassengerRideHistoryScreen> {
  bool _loading = true;
  String? _error;
  List<_HistoryEntry> _entries = const [];
  _HistoryFilter _filter = _HistoryFilter.all;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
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
        _error = 'Please login to see history.';
      });
      context.read<PassengerBadgeStore>().setPendingTrips(0);
      return;
    }
    final api = ApiClient(baseUrl: apiBase, authToken: token);
    try {
      // Fetch rides and merchant orders in parallel
      final results = await Future.wait([
        api.get('/rides/history').catchError((_) => <String, dynamic>{}),
        api
            .get('/merchant-orders?per_page=50')
            .catchError((_) => <String, dynamic>{}),
      ]);

      final rideRes = results[0];
      final orderRes = results[1];

      final entries = <_HistoryEntry>[];

      if (rideRes is Map && rideRes['rides'] is List) {
        for (final item in (rideRes['rides'] as List)) {
          if (item is Map) {
            entries.add(_HistoryEntry.fromRide(
              item.map((k, v) => MapEntry(k.toString(), v)),
            ));
          }
        }
      }

      if (orderRes is Map) {
        final orderList = orderRes['orders'] ??
            orderRes['data'] ??
            (orderRes['order'] != null ? [orderRes['order']] : null);
        if (orderList is List) {
          for (final item in orderList) {
            if (item is Map) {
              entries.add(_HistoryEntry.fromMerchantOrder(
                item.map((k, v) => MapEntry(k.toString(), v)),
              ));
            }
          }
        }
      }

      // Sort newest first
      entries.sort((a, b) => b.createdAt.compareTo(a.createdAt));

      final pendingCount = entries
          .where((e) {
            final s = e.status.toLowerCase();
            return s != 'completed' && s != 'delivered' && s != 'cancelled';
          })
          .length;

      setState(() {
        _entries = entries;
        _loading = false;
      });
      context.read<PassengerBadgeStore>().setPendingTrips(pendingCount);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = userFacingError(err);
      });
      context.read<PassengerBadgeStore>().setPendingTrips(0);
    }
  }

  List<_HistoryEntry> get _filteredEntries {
    if (_filter == _HistoryFilter.all) return _entries;
    return _entries.where((e) {
      final s = e.status.toLowerCase();
      if (_filter == _HistoryFilter.completed) {
        return s == 'completed' || s == 'delivered';
      }
      if (_filter == _HistoryFilter.cancelled) {
        return s == 'cancelled';
      }
      return true;
    }).toList();
  }

  void _handleEntryTap(_HistoryEntry e) {
    final status = e.status.trim().toLowerCase();
    if (e.isMerchantOrder) {
      // Active merchant orders → order tracking; delivered/cancelled → receipt
      if (status == 'delivered' || status == 'cancelled') {
        _showReceipt(e);
      } else {
        Navigator.pushNamed(context, '/order-tracking', arguments: e.id);
      }
    } else {
      // Rides
      if (status == 'completed') {
        Navigator.pushNamed(context, '/ride-detail',
            arguments: {'ride': e.raw});
      } else if (status == 'requested') {
        Navigator.pushNamed(context, '/ride-select', arguments: {'ride': e.raw});
      } else {
        Navigator.pushNamed(context, '/live-tracking',
            arguments: {'ride': e.raw});
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final stats = _HistoryStats.from(_entries);
    return ResponsiveScaffold(
      body: Column(
        children: [
          PremiumHeader(
            title: 'History',
            subtitle: 'Rides & orders in one place',
            onBack: () => Navigator.maybePop(context),
            bottom: GradientCard(
              colors: [
                Colors.white.withValues(alpha: 0.15),
                Colors.white.withValues(alpha: 0.05)
              ],
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
              child: Row(
                children: [
                  _HeaderStat(
                      label: 'Total', value: stats.total.toString()),
                  _HeaderDivider(),
                  _HeaderStat(
                      label: 'Completed', value: stats.completed.toString()),
                  _HeaderDivider(),
                  _HeaderStat(
                      label: 'Spent',
                      value: stats.totalSpentFormatted,
                      isMonetary: true),
                ],
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: ShimmerLoader(height: 200))
                : RefreshIndicator(
                    onRefresh: _load,
                    displacement: 20,
                    color: AppTheme.primary,
                    child: ListView(
                      padding:
                          const EdgeInsets.fromLTRB(16, 20, 16, 40),
                      children: [
                        if (_error != null)
                          SurfaceCard(
                            color: Colors.redAccent.withValues(alpha: 0.05),
                            child: Text(_error!,
                                style: const TextStyle(
                                    color: Colors.redAccent)),
                          ),
                        _HistoryFilterChips(
                          selected: _filter,
                          onChanged: (v) =>
                              setState(() => _filter = v ?? _filter),
                        ),
                        const SizedBox(height: 8),
                        if (_filteredEntries.isEmpty)
                          _buildEmptyState()
                        else
                          _GroupedEntryList(
                            entries: _filteredEntries,
                            onTap: _handleEntryTap,
                            onReceipt: _showReceipt,
                          ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        children: [
          const SizedBox(height: 60),
          Icon(Icons.history_toggle_off_rounded,
              size: 64, color: AppTheme.muted.withValues(alpha: 0.3)),
          const SizedBox(height: 24),
          const Text('No history yet',
              style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 18,
                  color: AppTheme.muted)),
          const SizedBox(height: 8),
          const Text('Your rides and orders will appear here.',
              style: TextStyle(color: AppTheme.muted)),
          const SizedBox(height: 32),
          ElevatedButton(onPressed: _load, child: const Text('Refresh')),
        ],
      ),
    );
  }

  void _showReceipt(_HistoryEntry e) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ReceiptSheet(entry: e),
    );
  }
}

// ─── Header stat ─────────────────────────────────────────────────────────────

class _HeaderStat extends StatelessWidget {
  final String label;
  final String value;
  final bool isMonetary;
  const _HeaderStat(
      {required this.label, required this.value, this.isMonetary = false});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(value,
              style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: isMonetary ? 14 : 20,
                  letterSpacing: -0.5)),
          const SizedBox(height: 4),
          Text(label.toUpperCase(),
              style: const TextStyle(
                  color: Colors.white60,
                  fontSize: 8,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8)),
        ],
      ),
    );
  }
}

class _HeaderDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) =>
      Container(width: 1, height: 30, color: Colors.white.withValues(alpha: 0.15));
}

// ─── Filter chips ─────────────────────────────────────────────────────────────

class _HistoryFilterChips extends StatelessWidget {
  final _HistoryFilter selected;
  final ValueChanged<_HistoryFilter?> onChanged;
  const _HistoryFilterChips(
      {required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
          color: AppTheme.surfaceSubtle,
          borderRadius: BorderRadius.circular(16)),
      child: Row(
        children: _HistoryFilter.values.map((f) {
          final isSelected = selected == f;
          final label = f.name[0].toUpperCase() + f.name.substring(1);
          return Expanded(
            child: GestureDetector(
              onTap: () => onChanged(f),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: isSelected ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: isSelected
                      ? [
                          BoxShadow(
                              color: Colors.black.withValues(alpha: 0.05),
                              blurRadius: 10,
                              offset: const Offset(0, 4))
                        ]
                      : null,
                ),
                child: Center(
                  child: Text(label,
                      style: TextStyle(
                          fontWeight: isSelected
                              ? FontWeight.w800
                              : FontWeight.w600,
                          color: isSelected ? AppTheme.primary : AppTheme.muted,
                          fontSize: 13)),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

// ─── Grouped list ─────────────────────────────────────────────────────────────

class _GroupedEntryList extends StatelessWidget {
  final List<_HistoryEntry> entries;
  final ValueChanged<_HistoryEntry> onTap;
  final ValueChanged<_HistoryEntry> onReceipt;
  const _GroupedEntryList(
      {required this.entries, required this.onTap, required this.onReceipt});

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<_HistoryEntry>>{};
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));

    for (final e in entries) {
      final day = DateTime(
          e.createdAt.year, e.createdAt.month, e.createdAt.day);
      final key = day == today
          ? 'Today'
          : (day == yesterday
              ? 'Yesterday'
              : DateFormat('MMMM d, yyyy').format(day));
      groups.putIfAbsent(key, () => []).add(e);
    }

    return Column(
      children: groups.keys.map((key) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 24, 0, 16),
              child: Text(key.toUpperCase(),
                  style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                      color: AppTheme.muted,
                      letterSpacing: 1.2)),
            ),
            ...groups[key]!.asMap().entries.map((me) => SlideUpItem(
                  index: me.key,
                  child: _HistoryCard(
                    entry: me.value,
                    onTap: () => onTap(me.value),
                    onReceipt: () => onReceipt(me.value),
                  ),
                )),
          ],
        );
      }).toList(),
    );
  }
}

// ─── History card ─────────────────────────────────────────────────────────────

class _HistoryCard extends StatelessWidget {
  final _HistoryEntry entry;
  final VoidCallback onTap;
  final VoidCallback onReceipt;
  const _HistoryCard(
      {required this.entry, required this.onTap, required this.onReceipt});

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final status = e.status;
    final statusLower = status.toLowerCase();
    final isCompleted = statusLower == 'completed' || statusLower == 'delivered';
    final isCancelled = statusLower == 'cancelled';
    final statusColor = isCompleted
        ? AppTheme.secondary
        : (isCancelled ? Colors.redAccent : AppTheme.primary);

    return SurfaceCard(
      padding: const EdgeInsets.all(20),
      margin: const EdgeInsets.only(bottom: 16),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Type badge
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: (e.isMerchantOrder
                          ? AppTheme.primary
                          : AppTheme.secondary)
                      .withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      e.isMerchantOrder
                          ? Icons.storefront_rounded
                          : Icons.local_shipping_rounded,
                      size: 10,
                      color: e.isMerchantOrder
                          ? AppTheme.primary
                          : AppTheme.secondary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      e.isMerchantOrder ? 'ORDER' : 'RIDE',
                      style: TextStyle(
                          color: e.isMerchantOrder
                              ? AppTheme.primary
                              : AppTheme.secondary,
                          fontWeight: FontWeight.w900,
                          fontSize: 9,
                          letterSpacing: 0.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _StatusBadge(label: status, color: statusColor),
              const Spacer(),
              Text(_formatMoney(e.total),
                  style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 18,
                      letterSpacing: -0.5)),
            ],
          ),
          const SizedBox(height: 16),
          _RoutePath(from: e.fromLabel, to: e.toLabel),
          const SizedBox(height: 16),
          Row(
            children: [
              Text(
                e.isMerchantOrder
                    ? (e.merchantName ?? 'Store order')
                    : (e.driverName ?? 'Delivery #${e.id}'),
                style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: AppTheme.textSecondary),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: onReceipt,
                icon: const Icon(Icons.receipt_long_rounded, size: 16),
                label: const Text('Receipt',
                    style: TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 12)),
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.muted,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12),
                  backgroundColor: AppTheme.surfaceSubtle,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final String label;
  final Color color;
  const _StatusBadge({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8)),
      child: Text(label.toUpperCase(),
          style: TextStyle(
              color: color,
              fontWeight: FontWeight.w900,
              fontSize: 10,
              letterSpacing: 0.5)),
    );
  }
}

class _RoutePath extends StatelessWidget {
  final String from;
  final String to;
  const _RoutePath({required this.from, required this.to});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Column(
          children: [
            const Icon(Icons.trip_origin_rounded,
                size: 14, color: AppTheme.primary),
            Container(
                width: 2,
                height: 20,
                color: AppTheme.border.withValues(alpha: 0.5)),
            const Icon(Icons.location_on_rounded,
                size: 14, color: AppTheme.secondary),
          ],
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(from,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600)),
              const SizedBox(height: 16),
              Text(to,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ],
    );
  }
}

// ─── Receipt sheet ────────────────────────────────────────────────────────────

class _ReceiptSheet extends StatelessWidget {
  final _HistoryEntry entry;
  const _ReceiptSheet({required this.entry});

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final r = e.raw;
    return SheetSurface(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Text(
              e.isMerchantOrder ? 'ORDER RECEIPT' : 'TRANSACTION RECEIPT',
              style: const TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 12,
                  color: AppTheme.muted,
                  letterSpacing: 2),
            ),
          ),
          const SizedBox(height: 24),
          _ReceiptField(
              label: 'Total', value: _formatMoney(e.total), isTotal: true),
          const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Divider()),
          if (e.isMerchantOrder) ...[ 
            _ReceiptField(
                label: 'Subtotal', value: _formatMoney(r['subtotal'])),
            _ReceiptField(
                label: 'Delivery Fee',
                value: _formatMoney(r['delivery_fee'])),
            _ReceiptField(label: 'Merchant', value: e.merchantName ?? '--'),
          ] else ...[
            _ReceiptField(
                label: 'Base Fare', value: _formatMoney(r['fare'])),
            _ReceiptField(
                label: 'Discount',
                value: '- ${_formatMoney(r['promo_discount'])}',
                color: AppTheme.secondary),
            _ReceiptField(
                label: 'Distance',
                value: r['distance_km'] != null
                    ? '${r['distance_km']} km'
                    : '--'),
          ],
          _ReceiptField(
              label: 'Date',
              value: _formatDate(r['created_at']?.toString())),
          const SizedBox(height: 32),
          ElevatedButton(
            onPressed: () => Navigator.pop(context),
            style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 18),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16))),
            child: const Text('Close',
                style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }
}

class _ReceiptField extends StatelessWidget {
  final String label;
  final String value;
  final bool isTotal;
  final Color? color;
  const _ReceiptField(
      {required this.label,
      required this.value,
      this.isTotal = false,
      this.color});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: TextStyle(
                  color: isTotal ? AppTheme.text : AppTheme.muted,
                  fontWeight:
                      isTotal ? FontWeight.w800 : FontWeight.w600,
                  fontSize: isTotal ? 16 : 14)),
          Text(value,
              style: TextStyle(
                  color: color ?? AppTheme.text,
                  fontWeight: FontWeight.w900,
                  fontSize: isTotal ? 22 : 14)),
        ],
      ),
    );
  }
}

// ─── Stats ────────────────────────────────────────────────────────────────────

class _HistoryStats {
  final int total;
  final int completed;
  final double totalSpent;

  _HistoryStats(
      {required this.total,
      required this.completed,
      required this.totalSpent});

  factory _HistoryStats.from(List<_HistoryEntry> entries) {
    final total = entries.length;
    final completed = entries.where((e) {
      final s = e.status.toLowerCase();
      return s == 'completed' || s == 'delivered';
    }).length;
    final spent = entries.fold(0.0, (sum, e) {
      final s = e.status.toLowerCase();
      if (s == 'completed' || s == 'delivered') return sum + e.total;
      return sum;
    });
    return _HistoryStats(
        total: total, completed: completed, totalSpent: spent);
  }

  String get totalSpentFormatted {
    final formatter =
        NumberFormat.currency(symbol: '₦', decimalDigits: 0);
    return formatter.format(totalSpent);
  }
}

// ─── Helpers ──────────────────────────────────────────────────────────────────

String _formatDate(String? iso) {
  if (iso == null) return '';
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return iso;
  return DateFormat('MMM d, yyyy • h:mm a').format(parsed);
}

String _formatMoney(dynamic value) {
  double amount = 0;
  if (value is num) amount = value.toDouble();
  if (value is String) amount = double.tryParse(value) ?? 0;
  final formatter = NumberFormat.currency(symbol: '₦', decimalDigits: 0);
  return formatter.format(amount);
}
