import 'package:core/auth_store.dart';
import 'package:core/theme.dart';
import 'package:core/utils/safe_map.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api_config.dart';
import 'package:core/api_client.dart';
import 'package:core/ui_primitives.dart';

class DriverEarningsScreen extends StatefulWidget {
  const DriverEarningsScreen({super.key});

  @override
  State<DriverEarningsScreen> createState() => _DriverEarningsScreenState();
}

class _DriverEarningsScreenState extends State<DriverEarningsScreen> {
  bool _loading = true;
  String? _error;
  String _currency = 'NGN';
  double _weekTotal = 0;
  double _weekHours = 0;
  double _avgPerRide = 0;
  double _rating = 5.0;
  List<Map<String, dynamic>> _recentTrips = const [];
  List<_DailyEarnings> _weekSeries = const [];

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

    final auth = context.read<AuthStore>();
    final token = auth.token;
    if (token == null) {
      setState(() {
        _loading = false;
        _error = 'Not authenticated';
      });
      return;
    }

    final api = ApiClient(baseUrl: apiBase, authToken: token);

    try {
      final results = await Future.wait([
        api.get('/driver/earnings'),
        api.get('/driver/trips'),
      ]);

      final earnings = safeMap(results[0]);
      final tripsPayload = safeMap(results[1]);
      final rides = (tripsPayload['rides'] as List?) ?? const [];

      final weekTotal = _readDouble(earnings['week_total']) ?? 0;
      final currency = earnings['currency']?.toString() ?? 'NGN';

      final completedTrips = rides
          .whereType<Map>()
          .map(safeMap)
          .where((ride) => (ride['status'] ?? '').toString() == 'completed')
          .toList();

      final now = DateTime.now();
      final weekStart = now.subtract(const Duration(days: 6));
      final recent = completedTrips
          .where((ride) {
            final completedAt = _parseDate(ride['completed_at']);
            return completedAt != null && completedAt.isAfter(weekStart);
          })
          .toList();

      final weeklyHours = _sumHours(recent);
      final avgPerRide =
          recent.isEmpty ? 0.0 : (weekTotal / recent.length.toDouble());

      final weekSeries = _buildWeekSeries(recent, now);
      final recentTrips = completedTrips.take(5).toList();
      final rating = _readDouble(safeMap(auth.user?['driver'])['rating']) ?? 5.0;

      if (!mounted) return;
      setState(() {
        _currency = currency;
        _weekTotal = weekTotal;
        _weekHours = weeklyHours;
        _avgPerRide = avgPerRide;
        _rating = rating;
        _weekSeries = weekSeries;
        _recentTrips = recentTrips;
        _loading = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.toString();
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
            subtitle: 'You earned ${formatMoney(_weekTotal, currency: _currency)} this week',
            onBack: () => Navigator.maybePop(context),
            bottom: GradientCard(
              colors: [Colors.white.withValues(alpha: 0.15), Colors.white.withValues(alpha: 0.05)],
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('WEEKLY PROGRESS', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w800, fontSize: 10, letterSpacing: 1.2)),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(_currency, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w600)),
                      const SizedBox(width: 4),
                      AnimatedCounter(
                        value: _weekTotal,
                        style: const TextStyle(color: Colors.white, fontSize: 36, fontWeight: FontWeight.w900, letterSpacing: -1),
                        decimals: 0,
                      ),
                    ],
                  ),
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
                      padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
                      children: [
                        if (_error != null)
                          SurfaceCard(
                            color: Colors.redAccent.withValues(alpha: 0.05),
                            child: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
                          ),
                        
                        _SectionHeader(title: 'Overview'),
                        TwoCol(
                          children: [
                            StatTile(
                              label: 'Total Rides',
                              value: _weekSeries.fold<int>(0, (sum, item) => sum + item.rides).toString(),
                              icon: Icons.delivery_dining_rounded,
                              color: AppTheme.primary,
                            ),
                            StatTile(
                              label: 'Hours Online',
                              value: _weekHours.toStringAsFixed(1),
                              icon: Icons.schedule_rounded,
                              color: Colors.blueAccent,
                            ),
                            StatTile(
                              label: 'Avg/Ride',
                              value: formatMoney(_avgPerRide, currency: _currency),
                              icon: Icons.payments_rounded,
                              color: AppTheme.accent,
                            ),
                            StatTile(
                              label: 'Rating',
                              value: _rating.toStringAsFixed(1),
                              icon: Icons.star_rounded,
                              color: Colors.orangeAccent,
                            ),
                          ],
                        ),
                        
                        const SizedBox(height: 32),
                        _SectionHeader(title: 'Weekly Breakdown'),
                        _ChartCard(series: _weekSeries, currency: _currency),
                        
                        const SizedBox(height: 32),
                        _SectionHeader(title: 'Recent Trips'),
                        if (_recentTrips.isEmpty)
                          const Center(child: Text('No recent trips', style: TextStyle(color: AppTheme.muted)))
                        else
                          ...List.generate(_recentTrips.length, (i) {
                            return SlideUpItem(
                              index: i,
                              child: _TripRow(trip: _recentTrips[i], currency: _currency),
                            );
                          }),
                      ],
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
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: AppTheme.muted, letterSpacing: 1.1),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppTheme.primary, AppTheme.secondary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 18,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                onPressed: onBack,
                icon: const Icon(Icons.arrow_back_ios_new),
                color: AppTheme.surface,
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Earnings',
            style: TextStyle(
              color: AppTheme.surface,
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Track your weekly progress and ride payouts.',
            style: TextStyle(color: Color(0xFFE3F4EA)),
          ),
        ],
      ),
    );
  }
}

class _StatsGrid extends StatelessWidget {
  const _StatsGrid({
    required this.currency,
    required this.weekTotal,
    required this.weekHours,
    required this.avgPerRide,
    required this.rating,
    required this.ridesCount,
  });

  final String currency;
  final double weekTotal;
  final double weekHours;
  final double avgPerRide;
  final double rating;
  final int ridesCount;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        _StatCard(
          title: 'This week',
          value: formatMoney(weekTotal, currency: currency),
          icon: Icons.payments_outlined,
        ),
        _StatCard(
          title: 'Completed rides',
          value: ridesCount.toString(),
          icon: Icons.delivery_dining_rounded,
        ),
        _StatCard(
          title: 'Hours on road',
          value: weekHours.toStringAsFixed(1),
          icon: Icons.schedule_rounded,
        ),
        _StatCard(
          title: 'Avg per ride',
          value: formatMoney(avgPerRide, currency: currency),
          icon: Icons.bar_chart_rounded,
        ),
        _StatCard(
          title: 'Rating',
          value: rating.toStringAsFixed(1),
          icon: Icons.star_rounded,
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.title,
    required this.value,
    required this.icon,
  });

  final String title;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: (MediaQuery.of(context).size.width - 52) / 2,
      child: SurfaceCard(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: AppTheme.primary),
            ),
            const SizedBox(height: 12),
            Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
            ),
            const SizedBox(height: 4),
            Text(
              title,
              style: const TextStyle(color: AppTheme.muted, fontSize: 12),
            ),
          ],
        ),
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
          Row(
            children: [
              const Text(
                'Weekly breakdown',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
              ),
              const Spacer(),
              Text(
                formatMoney(
                  series.fold<double>(0, (sum, item) => sum + item.amount),
                  currency: currency,
                ),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppTheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (series.isEmpty)
            const Text(
              'No completed rides yet this week.',
              style: TextStyle(color: AppTheme.muted),
            )
          else
            SizedBox(
              height: 140,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: series
                    .map(
                      (item) => Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                item.amount == 0
                                    ? '-'
                                    : formatMoney(
                                        item.amount,
                                        currency: currency,
                                      ),
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: AppTheme.muted,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Container(
                                height: _barHeight(item.amount, maxValue),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  gradient: const LinearGradient(
                                    colors: [
                                      AppTheme.primaryLight,
                                      AppTheme.primary,
                                    ],
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                item.label,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppTheme.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
        ],
      ),
    );
  }

  double _barHeight(double value, double maxValue) {
    if (maxValue <= 0) return 8;
    return 12 + (value / maxValue) * 88;
  }
}

class _RecentTrips extends StatelessWidget {
  const _RecentTrips({required this.trips, required this.currency});

  final List<Map<String, dynamic>> trips;
  final String currency;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Recent trips',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          const SizedBox(height: 12),
          if (trips.isEmpty)
            const Text(
              'No completed trips yet.',
              style: TextStyle(color: AppTheme.muted),
            )
          else
            ...trips.map((trip) => _TripRow(trip: trip, currency: currency)),
        ],
      ),
    );
  }
}

class _TripRow extends StatelessWidget {
  const _TripRow({required this.trip, required this.currency});

  final Map<String, dynamic> trip;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final pickup = trip['pickup_address']?.toString() ?? '';
    final dropoff = trip['dropoff_address']?.toString() ?? '';
    final earnings = _driverEarnings(trip);
    final completedAt = _parseDate(trip['completed_at']);
    final label = completedAt == null
        ? 'Completed'
        : '${completedAt.day}/${completedAt.month} - ${completedAt.hour.toString().padLeft(2, '0')}:${completedAt.minute.toString().padLeft(2, '0')}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SurfaceCard(
        padding: const EdgeInsets.all(14),
        radius: 16,
        color: AppTheme.primarySoft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              pickup.isNotEmpty && dropoff.isNotEmpty
                  ? '$pickup -> $dropoff'
                  : 'Delivery trip',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Text(
                  label,
                  style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
                const Spacer(),
                Text(
                  formatMoney(earnings, currency: currency),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DailyEarnings {
  const _DailyEarnings({
    required this.label,
    required this.amount,
    required this.rides,
  });

  final String label;
  final double amount;
  final int rides;
}

List<_DailyEarnings> _buildWeekSeries(
  List<Map<String, dynamic>> trips,
  DateTime now,
) {
  final totals = <String, double>{};
  final rides = <String, int>{};
  for (int i = 0; i < 7; i++) {
    final day = DateTime(now.year, now.month, now.day - (6 - i));
    final key = _dayKey(day);
    totals[key] = 0;
    rides[key] = 0;
  }

  for (final trip in trips) {
    final completedAt = _parseDate(trip['completed_at']);
    if (completedAt == null) continue;
    final key = _dayKey(completedAt);
    if (!totals.containsKey(key)) continue;
    totals[key] = (totals[key] ?? 0) + _driverEarnings(trip);
    rides[key] = (rides[key] ?? 0) + 1;
  }

  return totals.entries.map((entry) {
    final date = _parseDayKey(entry.key);
    final label = date == null ? '' : _weekdayLabel(date);
    return _DailyEarnings(
      label: label,
      amount: entry.value,
      rides: rides[entry.key] ?? 0,
    );
  }).toList();
}

double _sumHours(List<Map<String, dynamic>> trips) {
  double total = 0;
  for (final trip in trips) {
    final start = _parseDate(trip['started_at']);
    final end = _parseDate(trip['completed_at']);
    if (start != null && end != null && end.isAfter(start)) {
      total += end.difference(start).inMinutes / 60.0;
    }
  }
  return total;
}

String _dayKey(DateTime date) {
  return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
}

DateTime? _parseDayKey(String key) {
  final parts = key.split('-');
  if (parts.length != 3) return null;
  final year = int.tryParse(parts[0]);
  final month = int.tryParse(parts[1]);
  final day = int.tryParse(parts[2]);
  if (year == null || month == null || day == null) return null;
  return DateTime(year, month, day);
}

String _weekdayLabel(DateTime date) {
  const labels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return labels[date.weekday - 1];
}

double? _readDouble(dynamic value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

double _driverEarnings(Map<String, dynamic> trip) {
  final explicit = _readDouble(trip['estimated_earnings']);
  if (explicit != null) return explicit;
  final fare = _readDouble(trip['fare']) ?? 0;
  return fare * 0.85;
}

DateTime? _parseDate(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  if (value is String && value.isNotEmpty) {
    return DateTime.tryParse(value);
  }
  return null;
}

String formatMoney(num? value, {String currency = 'NGN'}) {
  final amount = value ?? 0;
  final hasFraction = amount % 1 != 0;
  final parts = amount.toStringAsFixed(hasFraction ? 1 : 0).split('.');
  final whole = parts[0];
  final decimal = parts.length > 1 ? '.${parts[1]}' : '';
  final buffer = StringBuffer();
  for (int i = 0; i < whole.length; i++) {
    buffer.write(whole[i]);
    final remaining = whole.length - i - 1;
    if (remaining > 0 && remaining % 3 == 0) {
      buffer.write(',');
    }
  }
  return '$currency ${buffer.toString()}$decimal';
}
