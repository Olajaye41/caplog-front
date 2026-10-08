import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/theme.dart';

import '../api_config.dart';
import '../services/rider_badge_store.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/utils/error_message.dart';

class RiderTripHistoryScreen extends StatefulWidget {
  const RiderTripHistoryScreen({super.key});
  @override
  State<RiderTripHistoryScreen> createState() =>
      _RiderTripHistoryScreenState();
}

enum _HistoryFilter { all, completed, cancelled }

class _RiderTripHistoryScreenState extends State<RiderTripHistoryScreen> {
  bool _loading = true;
  String? _error;
  List<RiderTrip> _trips = [];
  _HistoryFilter _filter = _HistoryFilter.all;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadTrips());
  }

  Future<void> _loadTrips() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final token = context.read<AuthStore>().token;
    if (token == null) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Please sign in to view your deliveries.';
      });
      context.read<RiderBadgeStore>().setPendingTrips(0);
      return;
    }

    try {
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      final res = await api.get('/rides/history?role=driver');
      final payload = _normalizeRides(res);
      final trips = payload.map(RiderTrip.fromJson).toList();
      if (!mounted) return;
      final pendingCount = trips
          .where((trip) =>
              trip.status != TripStatus.completed &&
              trip.status != TripStatus.cancelled)
          .length;
      setState(() {
        _trips = trips;
        _loading = false;
      });
      context.read<RiderBadgeStore>().setPendingTrips(pendingCount);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = userMessage(err, fallback: 'Unable to load trip history right now.');
        _loading = false;
      });
      context.read<RiderBadgeStore>().setPendingTrips(0);
    }
  }

  List<Map<String, dynamic>> _normalizeRides(dynamic payload) {
    final rides = <Map<String, dynamic>>[];
    void add(dynamic item) {
      if (item is Map) {
        rides.add(item.map((key, value) => MapEntry(key.toString(), value)));
      }
    }

    if (payload is List) {
      for (final item in payload) {
        add(item);
      }
    } else if (payload is Map) {
      for (final candidate in [
        payload['rides'],
        payload['data'],
        payload['history'],
      ]) {
        if (candidate is List) {
          for (final item in candidate) {
            add(item);
          }
        }
      }
    }

    return rides;
  }

  List<RiderTrip> get _filteredTrips {
    if (_filter == _HistoryFilter.all) return _trips;
    return _trips.where((trip) {
      if (_filter == _HistoryFilter.completed) {
        return trip.status == TripStatus.completed;
      }
      if (_filter == _HistoryFilter.cancelled) {
        return trip.status == TripStatus.cancelled;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final stats = TripStats.fromTrips(_trips);

    return ResponsiveScaffold(
      body: Column(
        children: [
          PremiumHeader(
            title: 'Delivery History',
            subtitle: 'Track your completed and cancelled rides',
            onBack: () => Navigator.maybePop(context),
            bottom: GradientCard(
              colors: [Colors.white.withValues(alpha: 0.15), Colors.white.withValues(alpha: 0.05)],
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
              child: Row(
                children: [
                  _HeaderStat(label: 'Total Deliveries', value: stats.totalTrips.toString()),
                  _HeaderDivider(),
                  _HeaderStat(label: 'Completed', value: stats.completed.toString()),
                  _HeaderDivider(),
                  _HeaderStat(label: 'Earnings', value: stats.formattedEarnings, isMonetary: true),
                ],
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: ShimmerLoader(height: 200))
                : RefreshIndicator(
                    onRefresh: _loadTrips,
                    displacement: 20,
                    color: AppTheme.primary,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
                      children: [
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: NetworkErrorNotice(
                              message: _error!,
                              onRetry: _loadTrips,
                              onSignIn: isAuthError(_error)
                                  ? () => Navigator.pushNamed(context, '/login')
                                  : null,
                            ),
                          )
                        else ...[
                          _PremiumFilterChips(
                            selected: _filter,
                            onChanged: (value) => setState(() => _filter = value ?? _filter),
                          ),
                          const SizedBox(height: 8),
                          if (_filteredTrips.isEmpty)
                            _buildEmptyState()
                          else
                            _GroupedTripList(
                              trips: _filteredTrips,
                              onTap: _handleTripTap,
                            ),
                        ],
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
          Icon(Icons.history_toggle_off_rounded, size: 64, color: AppTheme.muted.withValues(alpha: 0.3)),
          const SizedBox(height: 24),
          const Text('No deliveries found', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18, color: AppTheme.muted)),
          const SizedBox(height: 8),
          const Text('Your past activity will appear here.', style: TextStyle(color: AppTheme.muted)),
          const SizedBox(height: 32),
          ElevatedButton(onPressed: _loadTrips, child: const Text('Refresh')),
        ],
      ),
    );
  }

  void _handleTripTap(RiderTrip trip) {
    if (trip.status == TripStatus.completed) {
      Navigator.pushNamed(
        context,
        '/ride-completed',
        arguments: {'ride': trip.raw},
      );
      return;
    }
    final statusRaw = (trip.raw['status'] ?? '').toString().toLowerCase();
    final accepted =
        trip.raw['driver_id'] != null || trip.raw['accepted_at'] != null;
    if (statusRaw == 'requested' && accepted) {
      Navigator.pushNamed(context, '/live-tracking',
          arguments: {'ride': trip.raw});
      return;
    }
    Navigator.pushNamed(context, '/nav', arguments: {'ride': trip.raw});
  }
}

class _HeaderStat extends StatelessWidget {
  final String label;
  final String value;
  final bool isMonetary;
  const _HeaderStat({required this.label, required this.value, this.isMonetary = false});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(value, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: isMonetary ? 14 : 20, letterSpacing: -0.5)),
          const SizedBox(height: 4),
          Text(label.toUpperCase(), style: const TextStyle(color: Colors.white60, fontSize: 8, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
        ],
      ),
    );
  }
}

class _HeaderDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(width: 1, height: 30, color: Colors.white.withValues(alpha: 0.15));
  }
}

class _PremiumFilterChips extends StatelessWidget {
  final _HistoryFilter selected;
  final ValueChanged<_HistoryFilter?> onChanged;
  const _PremiumFilterChips({required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSubtle,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: _HistoryFilter.values.map((filter) {
          final isSelected = selected == filter;
          final label = filter.name[0].toUpperCase() + filter.name.substring(1);
          return Expanded(
            child: GestureDetector(
              onTap: () => onChanged(filter),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: isSelected ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: isSelected ? [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10, offset: const Offset(0, 4))] : null,
                ),
                child: Center(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                      color: isSelected ? AppTheme.primary : AppTheme.muted,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _GroupedTripList extends StatelessWidget {
  const _GroupedTripList({required this.trips, this.onTap});

  final List<RiderTrip> trips;
  final ValueChanged<RiderTrip>? onTap;

  @override
  Widget build(BuildContext context) {
    if (trips.isEmpty) {
      return const _EmptyState();
    }

    // Group trips by date
    final groups = <String, List<RiderTrip>>{};
    for (final trip in trips) {
      final date = DateFormat('MMMM d, yyyy').format(trip.dateTime);
      groups.putIfAbsent(date, () => []).add(trip);
    }

    final sortedDates = groups.keys.toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final date in sortedDates) ...[
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 12, top: 24),
            child: Text(
              date.toUpperCase(),
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 12,
                color: AppTheme.muted,
                letterSpacing: 1.1,
              ),
            ),
          ),
          for (final trip in groups[date]!) ...[
            _TripCard(
              trip: trip,
              onTap: onTap != null ? () => onTap!(trip) : null,
            ),
            const SizedBox(height: 16),
          ],
        ],
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        children: [
          const SizedBox(height: 60),
          Icon(Icons.history_toggle_off_rounded, size: 64, color: AppTheme.muted.withValues(alpha: 0.3)),
          const SizedBox(height: 24),
          const Text('No deliveries found', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18, color: AppTheme.muted)),
          const SizedBox(height: 8),
          const Text('Your past activity will appear here.', style: TextStyle(color: AppTheme.muted)),
          const SizedBox(height: 32),
          ElevatedButton(onPressed: null, child: const Text('Refresh')),
        ],
      ),
    );
  }
}

class _TripCard extends StatelessWidget {
  const _TripCard({required this.trip, this.onTap});

  final RiderTrip trip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onTap,
        child: SurfaceCard(
          padding: const EdgeInsets.all(20),
          radius: 20,
          child: Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _TripAvatar(name: trip.passengerName),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              trip.passengerName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                                color: AppTheme.text,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              DateFormat('h:mm a').format(trip.dateTime),
                              style: TextStyle(
                                color: AppTheme.textSecondary,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 80), // Reserve space for overlay pill
                    ],
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Divider(height: 1, color: AppTheme.border),
                  ),
                  
                  // Timeline-style locations
                  Stack(
                    children: [
                      Positioned(
                        left: 4, top: 10, bottom: 10,
                        child: Container(
                          width: 1,
                          color: AppTheme.border.withValues(alpha: 0.5),
                        ),
                      ),
                      Column(
                        children: [
                          _TimelineRow(
                            label: trip.pickupLocation,
                            icon: Icons.radio_button_checked,
                            iconColor: AppTheme.primary,
                          ),
                          const SizedBox(height: 12),
                          _TimelineRow(
                            label: trip.dropoffLocation,
                            icon: Icons.location_on_rounded,
                            iconColor: AppTheme.secondary,
                          ),
                        ],
                      ),
                    ],
                  ),
                  
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            trip.formattedFare,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 20,
                              color: AppTheme.text,
                              letterSpacing: -0.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Text(
                                trip.distanceAndDuration,
                                style: TextStyle(
                                  color: AppTheme.muted,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Icon(Icons.star_rounded, size: 14, color: AppTheme.accent),
                              const SizedBox(width: 2),
                              Text(
                                trip.rating.toStringAsFixed(1),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      OutlinedButton.icon(
                        onPressed: () {},
                        icon: const Icon(Icons.receipt_outlined, size: 16),
                        label: const Text('Receipt'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppTheme.textSecondary,
                          side: const BorderSide(color: AppTheme.border),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              Positioned(
                top: 0,
                right: 0,
                child: _StatusPill(status: trip.status, label: trip.statusLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TripAvatar extends StatelessWidget {
  const _TripAvatar({required this.name});

  final String name;

  String get _initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    final buffer = StringBuffer();

    if (parts.isNotEmpty && parts.first.isNotEmpty) {
      buffer.write(parts.first[0]);
    }

    if (parts.length > 1 && parts[1].isNotEmpty) {
      buffer.write(parts[1][0]);
    }

    final result = buffer.toString().toUpperCase();
    return result.isEmpty ? '?' : result;
  }

  @override
  Widget build(BuildContext context) {
    return CircleAvatar(
      radius: 26,
      backgroundColor: AppTheme.primarySoft,
      child: Text(
        _initials.toUpperCase(),
        style: const TextStyle(
          color: AppTheme.primaryDark,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.status, required this.label});

  final TripStatus status;
  final String label;

  @override
  Widget build(BuildContext context) {
    final bool isCompleted = status == TripStatus.completed;
    final bool isCancelled = status == TripStatus.cancelled;
    final backgroundColor = isCompleted
        ? AppTheme.primarySoft
        : isCancelled
            ? const Color(0xFFFFE6E6)
            : AppTheme.primarySoft;
    final textColor = isCompleted
        ? AppTheme.primary
        : isCancelled
            ? const Color(0xFFE54C4C)
            : const Color(0xFF6B7288);

    return StatusPill(
      label: label,
      background: backgroundColor,
      foreground: textColor,
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({
    required this.label, 
    required this.icon, 
    required this.iconColor,
  });

  final String label;
  final IconData icon;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 10, color: iconColor),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppTheme.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

class RiderTrip {
  RiderTrip({
    required this.passengerName,
    required this.pickupLocation,
    required this.dropoffLocation,
    required this.dateTime,
    required this.fare,
    required this.rating,
    required this.distanceKm,
    required this.durationMinutes,
    required this.status,
    required this.statusLabel,
    Map<String, dynamic>? rawData,
  }) : raw = rawData ??
            {
              'pickup_address': pickupLocation,
              'dropoff_address': dropoffLocation,
              'status': status.name,
              'fare': fare,
              'distance_km': distanceKm,
              'id': dateTime.millisecondsSinceEpoch,
            };

  final String passengerName;
  final String pickupLocation;
  final String dropoffLocation;
  final DateTime dateTime;
  final double fare;
  final double rating;
  final double distanceKm;
  final int durationMinutes;
  final TripStatus status;
  final String statusLabel;
  final Map<String, dynamic> raw;

  String get formattedDate =>
      DateFormat('MMM d, yyyy \u2022 h:mm a').format(dateTime);

  String get formattedFare =>
      NumberFormat.currency(symbol: '\u20A6', decimalDigits: 0).format(fare);

  String get distanceAndDuration =>
      '${distanceKm.toStringAsFixed(1)} km \u2022 $durationMinutes min';

  factory RiderTrip.fromJson(Map<String, dynamic> json) {
    final data = _normalizeMap(json);
    final statusRaw = data['status']?.toString().trim().toLowerCase();
    final status = _parseTripStatus(statusRaw);
    final passengerName = _firstString(
      data,
      [
        'passenger_name',
        'rider_name',
        'passenger',
        'customer_name',
        'name',
      ],
      fallback: 'Delivery #${data['id'] ?? ''}',
    );
    final pickupLocation = _firstString(
      data,
      [
        'pickup_address',
        'pickup_location',
        'pickup',
      ],
      fallback: 'Unknown pickup',
    );
    final dropoffLocation = _firstString(
      data,
      [
        'dropoff_address',
        'dropoff_location',
        'dropoff',
      ],
      fallback: 'Unknown destination',
    );
    final statusLabel = _firstString(
      data,
      ['status', 'ride_status'],
      fallback: status.name,
    );

    return RiderTrip(
      passengerName: passengerName,
      pickupLocation: pickupLocation,
      dropoffLocation: dropoffLocation,
      dateTime: _firstDate(data),
      fare: _firstDouble(data, ['fare', 'total', 'amount']),
      rating: _firstDouble(data, ['passenger_rating', 'rating'], fallback: 5),
      distanceKm:
          _firstDouble(data, ['distance_km', 'distance', 'trip_distance']),
      durationMinutes:
          _firstInt(data, ['duration_minutes', 'duration', 'trip_duration']),
      status: status,
      statusLabel: _capitalize(statusLabel),
      rawData: data,
    );
  }
}

class TripStats {
  TripStats({
    required this.totalTrips,
    required this.completed,
    required this.earnings,
  });

  final int totalTrips;
  final int completed;
  final double earnings;

  String get formattedEarnings => NumberFormat.compactCurrency(
        symbol: '\u20A6',
        decimalDigits: 0,
      ).format(earnings);

  factory TripStats.fromTrips(List<RiderTrip> trips) {
    final completedTrips =
        trips.where((trip) => trip.status == TripStatus.completed).toList();
    final totalEarnings =
        completedTrips.fold<double>(0, (sum, trip) => sum + trip.fare);

    return TripStats(
      totalTrips: trips.length,
      completed: completedTrips.length,
      earnings: totalEarnings,
    );
  }
}

enum TripStatus { completed, cancelled, unknown }

TripStatus _parseTripStatus(String? value) {
  final normalized = value?.toLowerCase();
  if (normalized == 'completed') return TripStatus.completed;
  if (normalized == 'cancelled' || normalized == 'canceled') {
    return TripStatus.cancelled;
  }
  return TripStatus.unknown;
}

String _capitalize(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return trimmed;
  return '${trimmed[0].toUpperCase()}${trimmed.substring(1)}';
}

String _firstString(
  Map<String, dynamic> data,
  List<String> keys, {
  required String fallback,
}) {
  for (final key in keys) {
    final value = data[key];
    final parsed = _stringFromAny(value);
    if (parsed != null && parsed.trim().isNotEmpty) return parsed;
  }
  return fallback;
}

double _firstDouble(Map<String, dynamic> data, List<String> keys,
    {double fallback = 0.0}) {
  for (final key in keys) {
    final value = data[key];
    final parsed = _toDouble(value);
    if (parsed != null) return parsed;
  }
  return fallback;
}

int _firstInt(Map<String, dynamic> data, List<String> keys,
    {int fallback = 0}) {
  for (final key in keys) {
    final value = data[key];
    final parsed = _toInt(value);
    if (parsed != null) return parsed;
  }
  return fallback;
}

DateTime _firstDate(Map<String, dynamic> data) {
  for (final candidate in [
    data['completed_at'],
    data['finished_at'],
    data['ended_at'],
    data['started_at'],
    data['created_at'],
    data['updated_at'],
  ]) {
    final parsed = _toDateTime(candidate);
    if (parsed != null) return parsed;
  }
  return DateTime.now();
}

double? _toDouble(dynamic value) {
  if (value is num) return value.toDouble();
  if (value is String) {
    final cleaned = value.replaceAll(',', '');
    return double.tryParse(cleaned);
  }
  return null;
}

int? _toInt(dynamic value) {
  if (value is int) return value;
  if (value is double) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

DateTime? _toDateTime(dynamic value) {
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  if (value is double) {
    return DateTime.fromMillisecondsSinceEpoch(value.toInt());
  }
  return null;
}

Map<String, dynamic> _normalizeMap(Map<String, dynamic> raw) {
  final buffer = <String, dynamic>{};
  raw.forEach((key, value) {
    buffer[key.toString()] = value;
  });
  return buffer;
}

String? _stringFromAny(dynamic value) {
  if (value == null) return null;
  if (value is String) return value;
  if (value is num) return value.toString();
  if (value is Map) {
    final map = value.map((key, val) => MapEntry(key.toString(), val));
    final candidate = _firstNonEmpty(map, const [
      'full_name',
      'name',
      'label',
      'address',
      'formatted_address',
      'title',
      'description',
    ]);
    if (candidate != null) return candidate;
  }
  if (value is List) {
    final items = value
        .map((v) => _stringFromAny(v))
        .whereType<String>()
        .where((v) => v.trim().isNotEmpty)
        .toList();
    if (items.isNotEmpty) return items.join(', ');
  }
  return value.toString();
}

String? _firstNonEmpty(Map<String, dynamic> data, List<String> keys) {
  for (final key in keys) {
    final raw = data[key];
    final parsed = _stringFromAny(raw);
    if (parsed != null && parsed.trim().isNotEmpty) return parsed;
  }
  return null;
}
