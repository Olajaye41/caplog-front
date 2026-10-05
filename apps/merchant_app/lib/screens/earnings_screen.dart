import 'package:core/auth_store.dart';
import 'package:core/theme.dart';
import 'package:core/utils/safe_map.dart';
import 'package:core/utils/error_message.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api_config.dart';
import 'package:core/api_client.dart';
import 'package:core/ui_primitives.dart';

class MerchantEarningsScreen extends StatefulWidget {
  final ApiClient? apiClient;
  const MerchantEarningsScreen({super.key, this.apiClient});

  @override
  State<MerchantEarningsScreen> createState() => _MerchantEarningsScreenState();
}

class _MerchantEarningsScreenState extends State<MerchantEarningsScreen> {
  bool _loading = true;
  bool _hasLoaded = false;
  String? _error;
  String _currency = 'NGN';
  double _weekTotal = 0;
  List<Map<String, dynamic>> _recentOrders = const [];
  List<_DailyEarnings> _weekSeries = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    final auth = context.read<AuthStore>();
    final token = auth.token;
    if (token == null && widget.apiClient == null) {
      setState(() {
        _loading = false;
        _error = 'Not authenticated';
      });
      return;
    }

    final api = widget.apiClient ?? ApiClient(baseUrl: apiBase, authToken: token);

    try {
      final results = await Future.wait([
        api.get('/merchant/earnings'),
      ]);

      final earnings = safeMap(results[0]);

      final weekTotal = _readDouble(earnings['week_total']) ?? 0;
      final currency = earnings['currency']?.toString() ?? 'NGN';
      final orders = (earnings['orders'] as List?) ?? const [];

      final now = DateTime.now();

      final completedOrders = orders
          .whereType<Map>()
          .map(safeMap)
          .where((o) =>
              (o['status'] ?? '').toString() == 'delivered' ||
              (o['status'] ?? '').toString() == 'completed')
          .toList();

      final weekSeries = _buildWeekSeries(completedOrders, now);
      final recentOrders = completedOrders.take(10).toList();

      if (!mounted) return;
      setState(() {
        _currency = currency;
        _weekTotal = weekTotal;
        _weekSeries = weekSeries;
        _recentOrders = recentOrders;
        _hasLoaded = true;
        _loading = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = userFacingError(err);
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      body: Column(
        children: [
          PremiumHeader(
            title: 'Earnings',
            subtitle: _hasLoaded
                ? 'This week: ${formatMoney(_weekTotal, currency: _currency)}'
                : (_error != null ? 'Earnings unavailable' : 'Loading earnings...'),
            onBack: Navigator.canPop(context) ? () => Navigator.maybePop(context) : null,
            bottom: _hasLoaded
                ? GradientCard(
                    colors: [
                      Colors.white.withValues(alpha: 0.15),
                      Colors.white.withValues(alpha: 0.05)
                    ],
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('WEEKLY REVENUE',
                            style: TextStyle(
                                color: Colors.white70,
                                fontWeight: FontWeight.w800,
                                fontSize: 10,
                                letterSpacing: 1.2)),
                        const SizedBox(height: 8),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(_currency,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w600)),
                            const SizedBox(width: 4),
                            AnimatedCounter(
                              value: _weekTotal,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 36,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -1),
                              decimals: 0,
                            ),
                          ],
                        ),
                      ],
                    ),
                  )
                : null,
          ),
          Expanded(
            child: _loading && !_hasLoaded
                ? const Center(child: ShimmerLoader(height: 200))
                : RefreshIndicator(
                    onRefresh: _load,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 800),
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
                          children: [
                            if (_error != null)
                              NetworkErrorNotice(
                                message: _error!,
                                stale: _hasLoaded,
                                onRetry: _load,
                                onSignIn: isAuthError(_error)
                                    ? () => Navigator.pushNamed(context, '/login')
                                    : null,
                              ),
                            if (_hasLoaded) ...[
                              const _SectionHeader(title: 'Weekly Breakdown'),
                              _ChartCard(series: _weekSeries, currency: _currency),
                              const SizedBox(height: 32),
                              const _SectionHeader(title: 'Recent Transactions'),
                              if (_recentOrders.isEmpty)
                                const Center(
                                    child: Text('No recent transactions',
                                        style: TextStyle(color: AppTheme.muted)))
                              else
                                ..._recentOrders.map((order) =>
                                    _OrderRow(order: order, currency: _currency)),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader({required this.title});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16, left: 4),
      child: Text(
        title.toUpperCase(),
        style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 13,
            color: AppTheme.muted,
            letterSpacing: 1.1),
      ),
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.series, required this.currency});
  final List<_DailyEarnings> series;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final maxValue = series.isEmpty
        ? 0.0
        : series.map((e) => e.amount).reduce((a, b) => a > b ? a : b);
    return SurfaceCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Revenue per day',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          const SizedBox(height: 24),
          SizedBox(
            height: 140,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: series
                  .map((item) => Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Container(
                              height: maxValue > 0
                                  ? (item.amount / maxValue) * 100
                                  : 4,
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              decoration: BoxDecoration(
                                color: AppTheme.primary,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(item.label,
                                style: const TextStyle(
                                    fontSize: 10, color: AppTheme.muted)),
                          ],
                        ),
                      ))
                  .toList(),
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderRow extends StatelessWidget {
  const _OrderRow({required this.order, required this.currency});
  final Map<String, dynamic> order;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final total = _readDouble(order['total']) ?? 0;
    final id = order['id'];
    final date = _parseDate(order['created_at']);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SurfaceCard(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Order #$id',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                if (date != null)
                  Text('${date.day}/${date.month} ${date.hour}:${date.minute}',
                      style:
                          const TextStyle(fontSize: 12, color: AppTheme.muted)),
              ],
            ),
            const Spacer(),
            Text(formatMoney(total, currency: currency),
                style: const TextStyle(
                    fontWeight: FontWeight.bold, color: AppTheme.primary)),
          ],
        ),
      ),
    );
  }
}

class _DailyEarnings {
  final String label;
  final double amount;
  _DailyEarnings(this.label, this.amount);
}

List<_DailyEarnings> _buildWeekSeries(
    List<Map<String, dynamic>> orders, DateTime now) {
  final labels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  final List<_DailyEarnings> series = [];
  for (int i = 6; i >= 0; i--) {
    final date = now.subtract(Duration(days: i));
    final label = labels[date.weekday - 1];
    double dayTotal = 0;
    for (var o in orders) {
      final od = _parseDate(o['created_at']);
      if (od != null &&
          od.year == date.year &&
          od.month == date.month &&
          od.day == date.day) {
        dayTotal += _readDouble(o['total']) ?? 0;
      }
    }
    series.add(_DailyEarnings(label, dayTotal));
  }
  return series;
}

double? _readDouble(dynamic value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

DateTime? _parseDate(dynamic value) {
  if (value == null) return null;
  if (value is String) return DateTime.tryParse(value);
  return null;
}

String formatMoney(num value, {String currency = '₦'}) {
  return '$currency${value.toStringAsFixed(2)}';
}
