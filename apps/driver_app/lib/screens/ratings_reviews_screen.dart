import 'package:core/auth_store.dart';
import 'package:core/theme.dart';
import 'package:core/utils/safe_map.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api_config.dart';
import 'package:core/api_client.dart';
import 'package:core/ui_primitives.dart';

class DriverRatingsReviewsScreen extends StatefulWidget {
  const DriverRatingsReviewsScreen({super.key});

  @override
  State<DriverRatingsReviewsScreen> createState() =>
      _DriverRatingsReviewsScreenState();
}

class _DriverRatingsReviewsScreenState
    extends State<DriverRatingsReviewsScreen> {
  bool _loading = true;
  String? _error;
  double _average = 0;
  int _totalReviews = 0;
  List<_ReviewEntry> _reviews = const [];
  Map<int, int> _distribution = const {};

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
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Not authenticated';
      });
      return;
    }

    final api = ApiClient(baseUrl: apiBase, authToken: token);
    try {
      final res = await api.get('/driver/trips');
      if (!mounted) return;

      final rides = (safeMap(res)['rides'] as List?) ?? const [];
      final entries = <_ReviewEntry>[];
      final distribution = {5: 0, 4: 0, 3: 0, 2: 0, 1: 0};

      for (final item in rides) {
        if (item is! Map) continue;
        final ride = safeMap(item);
        final rating = _readDouble(ride['passenger_rating']);
        if (rating == null) continue;
        final passenger = safeMap(ride['passenger']);
        final profile = safeMap(passenger['profile']);
        final name = passenger['full_name']?.toString() ??
            passenger['name']?.toString() ??
            profile['full_name']?.toString() ??
            'Passenger';
        final comment = ride['passenger_review']?.toString();
        final tags = _readTags(ride['passenger_tags']);
        final date = _parseDate(ride['passenger_rated_at']) ??
            _parseDate(ride['completed_at']);

        entries.add(
          _ReviewEntry(
            name: name,
            rating: rating,
            comment: comment,
            tags: tags,
            date: date,
          ),
        );

        final bucket = rating.round().clamp(1, 5);
        distribution[bucket] = (distribution[bucket] ?? 0) + 1;
      }

      entries.sort((a, b) {
        final aTime = a.date?.millisecondsSinceEpoch ?? 0;
        final bTime = b.date?.millisecondsSinceEpoch ?? 0;
        return bTime.compareTo(aTime);
      });

      final total = entries.length;
      final average = total == 0
          ? 0.0
          : entries.map((e) => e.rating).reduce((a, b) => a + b) / total;

      setState(() {
        _reviews = entries;
        _distribution = distribution;
        _average = average;
        _totalReviews = total;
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
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    PremiumHeader(
                      title: 'Ratings & Reviews',
                      subtitle: 'Passenger feedback from completed trips',
                      onBack: () => Navigator.pop(context),
                      bottom: SlideUpItem(
                        index: 0,
                        child: _OverviewCard(
                          average: _average,
                          total: _totalReviews,
                          distribution: _distribution,
                        ),
                      ),
                    ),
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: _load,
                        displacement: 20,
                        color: AppTheme.primary,
                        child: ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                          children: [
                            if (_error != null) ...[
                              Container(
                                padding: const EdgeInsets.all(16),
                                margin: const EdgeInsets.only(bottom: 20),
                                decoration: BoxDecoration(
                                  color: AppTheme.errorLight,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  _error!,
                                  style: const TextStyle(color: AppTheme.error, fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                            _ReviewsCard(reviews: _reviews),
                            const SizedBox(height: 24),
                            const _TipsCard(),
                            const SizedBox(height: 40),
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
}

class _OverviewCard extends StatelessWidget {
  const _OverviewCard({
    required this.average,
    required this.total,
    required this.distribution,
  });

  final double average;
  final int total;
  final Map<int, int> distribution;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                average == 0 ? '--' : average.toStringAsFixed(1),
                style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w900, letterSpacing: -1),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.star_rounded, color: Color(0xFFF59E0B), size: 28),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$total reviews',
                  style: const TextStyle(color: AppTheme.primary, fontWeight: FontWeight.w800, fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Column(
            children: List.generate(5, (index) {
              final star = 5 - index;
              final count = distribution[star] ?? 0;
              final ratio = total == 0 ? 0.0 : count / total;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    SizedBox(
                      width: 50,
                      child: Text('$star star',
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: LinearProgressIndicator(
                          value: ratio,
                          minHeight: 8,
                          backgroundColor: AppTheme.surfaceVariant,
                          valueColor: const AlwaysStoppedAnimation<Color>(
                            AppTheme.primary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 28,
                      child: Text(
                        count.toString(),
                        textAlign: TextAlign.right,
                        style: const TextStyle(color: AppTheme.muted, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _ReviewsCard extends StatelessWidget {
  const _ReviewsCard({required this.reviews});

  final List<_ReviewEntry> reviews;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.reviews_rounded, size: 20, color: AppTheme.primary),
            const SizedBox(width: 10),
            const Text(
              'Recent Reviews',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, letterSpacing: -0.5),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (reviews.isEmpty)
          const Text(
            'No reviews yet.',
            style: TextStyle(color: AppTheme.muted),
          )
        else
          ...reviews.take(10).map((review) => SlideUpItem(
                index: 2,
                child: _ReviewTile(review: review),
              )),
      ],
    );
  }
}

class _ReviewTile extends StatelessWidget {
  const _ReviewTile({required this.review});

  final _ReviewEntry review;

  @override
  Widget build(BuildContext context) {
    final dateLabel = review.date == null
        ? 'Completed trip'
        : '${review.date!.day}/${review.date!.month}/${review.date!.year}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppTheme.primarySoft,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: AppTheme.primary.withValues(alpha: 0.1),
                  child: Text(
                    review.initials,
                    style: const TextStyle(
                      color: AppTheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        review.name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        dateLabel,
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                _RatingPill(value: review.rating),
              ],
            ),
            if (review.comment != null && review.comment!.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                review.comment!,
                style: const TextStyle(fontSize: 13),
              ),
            ],
            if (review.tags.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: review.tags
                    .map(
                      (tag) => Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.primary.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          tag,
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppTheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RatingPill extends StatelessWidget {
  const _RatingPill({required this.value});

  final double value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.star_rounded, size: 14, color: Color(0xFFF59E0B)),
          const SizedBox(width: 4),
          Text(
            value.toStringAsFixed(1),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _TipsCard extends StatelessWidget {
  const _TipsCard();

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      padding: const EdgeInsets.all(20),
      color: AppTheme.primarySoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.tips_and_updates_rounded, color: AppTheme.primary),
              const SizedBox(width: 12),
              const Text(
                'Tips for better ratings',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Text('• Communicate clearly with passengers.', style: TextStyle(height: 1.5, fontWeight: FontWeight.w500)),
          const Text('• Handle packages carefully and confirm delivery.', style: TextStyle(height: 1.5, fontWeight: FontWeight.w500)),
          const Text('• Be punctual and respectful.', style: TextStyle(height: 1.5, fontWeight: FontWeight.w500)),
          const Text('• Keep your bike and gear clean.', style: TextStyle(height: 1.5, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }
}

class _ReviewEntry {
  const _ReviewEntry({
    required this.name,
    required this.rating,
    required this.comment,
    required this.tags,
    required this.date,
  });

  final String name;
  final double rating;
  final String? comment;
  final List<String> tags;
  final DateTime? date;

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return '?';
    final first = parts.first.isNotEmpty ? parts.first[0] : '?';
    final second = parts.length > 1 ? parts[1][0] : '';
    return (first + second).toUpperCase();
  }
}

List<String> _readTags(dynamic value) {
  if (value is List) {
    return value.whereType<String>().where((e) => e.trim().isNotEmpty).toList();
  }
  return const [];
}

double? _readDouble(dynamic value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

DateTime? _parseDate(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  if (value is String && value.isNotEmpty) {
    return DateTime.tryParse(value);
  }
  return null;
}
