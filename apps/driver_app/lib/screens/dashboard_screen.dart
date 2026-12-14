import 'dart:async';

import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/api_service.dart';
import 'package:core/services/polling.dart';
import 'package:core/services/ringtone_service.dart';
import 'package:core/theme.dart';
import 'package:core/utils/error_message.dart';
import 'package:core/utils/safe_map.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import 'package:core/utils/fcm_utils.dart';

import '../api_config.dart';
import '../providers/incoming_offer_notifier.dart';
import '../services/rider_badge_store.dart';
import '../services/location_broadcast_service.dart';
import 'package:core/ui_primitives.dart';

class RiderDashboardScreen extends StatefulWidget {
  const RiderDashboardScreen({
    super.key,
    this.apiClient,
    this.positionProvider,
  });

  final ApiClient? apiClient;
  final Future<Position?> Function()? positionProvider;

  @override
  State<RiderDashboardScreen> createState() => _RiderDashboardScreenState();
}

class _RiderDashboardScreenState extends State<RiderDashboardScreen> {
  List<Map<String, dynamic>> _offers = const <Map<String, dynamic>>[];
  bool _loadingOffers = true;
  String? _loadError;
  int? _acceptingId;
  Poller<List<Map<String, dynamic>>>? _offerPoller;
  Position? _lastKnownPosition;

  DashboardStats _stats = const DashboardStats();
  bool _loadingStats = true;
  bool _hasLoadedStats = false;
  String? _statsError;
  bool? _active;
  bool? _online;
  bool _togglingOnline = false;
  String? _onlineError;
  String _currency = 'NGN';
  int _totalTrips = 0;
  IncomingOfferNotifier? _offerNotifier;
  int _lastHandledOfferRevision = 0;
  Set<String> _knownOfferIds = const <String>{};

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthStore>();
    final rider = safeMap(auth.user?['driver']);
    _active = rider['active'] == true;
    _online = (rider['online'] == true) || (rider['active'] == true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_reloadAll());
      unawaited(_startPings());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final notifier = context.read<IncomingOfferNotifier>();
    if (_offerNotifier == notifier) return;
    _offerNotifier?.removeListener(_handleIncomingOfferChanged);
    _offerNotifier = notifier;
    _lastHandledOfferRevision = notifier.revision;
    notifier.addListener(_handleIncomingOfferChanged);
  }

  @override
  void dispose() {
    _offerNotifier?.removeListener(_handleIncomingOfferChanged);
    RingtoneService.stop();
    _stopPings();
    _offerPoller?.stop();
    super.dispose();
  }

  void _handleIncomingOfferChanged() {
    final revision = _offerNotifier?.revision ?? 0;
    if (revision == _lastHandledOfferRevision) return;
    _lastHandledOfferRevision = revision;
    if (!mounted) return;
    unawaited(_loadOffers());
  }

  Future<void> _reloadAll() async {
    final auth = context.read<AuthStore>();
    unawaited(FcmUtils.registerToken()); // Ensure token is registered
    Future<void> refreshProfile() async {
      try {
        await auth.refreshProfile(baseUrl: apiBase);
      } catch (err) {
        // Stats and offers have their own retryable states; keep loading them
        // even when the optional profile refresh is unavailable.
        debugPrint('dashboard_screen: profile refresh failed: $err');
      }
    }

    await Future.wait<void>([
      refreshProfile(),
      _loadStats(),
      _loadOffers(),
    ]);
    if (!mounted) return;
    final rider = safeMap(auth.user?['driver']);
    setState(() {
      _active = rider['active'] == true;
      _online = (rider['online'] == true) || (rider['active'] == true);
    });
  }

  Future<void> _loadOffers() async {
    if (!mounted) return;
    setState(() {
      _loadingOffers = true;
      _loadError = null;
    });
    final auth = context.read<AuthStore>();
    final token = auth.token;
    if (token == null) {
      if (!mounted) return;
      setState(() {
        _offers = const <Map<String, dynamic>>[];
        _loadingOffers = false;
      });
      _syncOfferRingtone(const <Map<String, dynamic>>[]);
      return;
    }
    unawaited(_startPings());
    final api = _apiClient(token);
    try {
      final position = await _ensurePosition();
      if (position == null) {
        if (!mounted) return;
        setState(() {
          _loadError = 'Location required to fetch nearby offers.';
          _loadingOffers = false;
        });
        return;
      }
      final res = await api.get(_offersPath(position));
      final offers = _parseOffers(res);
      if (!mounted) return;
      setState(() {
        _offers = offers;
        _loadingOffers = false;
      });
      _syncOfferRingtone(offers);
      _startOfferPolling();
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _loadError = userFacingError(err);
        _loadingOffers = false;
      });
    }
  }

  List<Map<String, dynamic>> _parseOffers(dynamic res) {
    final nextOffers = <Map<String, dynamic>>[];
    final raw = res is Map ? res['offers'] : null;
    if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          nextOffers
              .add(item.map((key, value) => MapEntry(key.toString(), value)));
        }
      }
    }
    return nextOffers;
  }

  void _syncOfferRingtone(
    List<Map<String, dynamic>> offers, {
    bool ringForNewOffers = true,
  }) {
    final nextIds = offers
        .map((offer) => (offer['id'] ?? offer['ride_id'])?.toString())
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet();
    final hasNewOffer = nextIds.any((id) => !_knownOfferIds.contains(id));
    _knownOfferIds = nextIds;

    if (nextIds.isEmpty) {
      RingtoneService.stop();
      return;
    }
    if (ringForNewOffers && hasNewOffer) {
      RingtoneService.start();
    }
  }

  void _startOfferPolling() {
    if (_offerPoller != null) return;
    final poller = Poller<List<Map<String, dynamic>>>(
      interval: const Duration(seconds: 8),
      fn: () async {
        final auth = context.read<AuthStore>();
        final token = auth.token;
        if (token == null) return const <Map<String, dynamic>>[];
        final position = await _ensurePosition();
        if (position == null) return const <Map<String, dynamic>>[];
        final api = _apiClient(token);
        final res = await api.get(_offersPath(position));
        return _parseOffers(res);
      },
      onData: (offers) {
        if (!mounted || _loadingOffers) return;
        setState(() => _offers = offers);
        _syncOfferRingtone(offers);
      },
    );
    _offerPoller = poller;
    poller.start(runImmediately: true);
  }

  Future<void> _loadStats() async {
    if (!mounted) return;
    setState(() {
      _loadingStats = true;
      _statsError = null;
    });
    final auth = context.read<AuthStore>();
    final token = auth.token;
    if (token == null) {
      if (!mounted) return;
      setState(() {
        _stats = const DashboardStats();
        _loadingStats = false;
      });
      return;
    }
    final api = _apiClient(token);
    try {
      final tripsFuture = api.get('/driver/trips');
      final earningsFuture = api.get('/driver/earnings');
      final results = await Future.wait([tripsFuture, earningsFuture]);
      final ridesRaw = safeMap(results[0])['rides'];
      final rideMaps = <Map<String, dynamic>>[];
      if (ridesRaw is List) {
        for (final item in ridesRaw) {
          rideMaps.add(safeMap(item));
        }
      }
      final now = DateTime.now();
      final todayStart = DateTime(now.year, now.month, now.day);
      final weekStart = now.subtract(const Duration(days: 7));
      double todayEarnings = 0;
      int todayRides = 0;
      double onlineMinutes = 0;
      int weekRides = 0;
      int totalRides = 0;

      for (final ride in rideMaps) {
        final status = ride['status']?.toString();
        if (status != 'completed') continue;
        final completedAt = _parseDate(ride['completed_at']);
        if (completedAt == null) continue;
        final earnings = _riderEarnings(ride);
        totalRides += 1;
        if (!completedAt.isBefore(todayStart)) {
          todayEarnings += earnings;
          todayRides += 1;
        }
        if (!completedAt.isBefore(weekStart)) {
          weekRides += 1;
        }
        final startedAt =
            _parseDate(ride['started_at']) ?? _parseDate(ride['accepted_at']);
        if (startedAt != null &&
            !completedAt.isBefore(todayStart) &&
            completedAt.isAfter(startedAt)) {
          onlineMinutes +=
              completedAt.difference(startedAt).inMinutes.toDouble();
        }
      }

      final earningsMap = safeMap(results[1]);
      final weekTotal = _readDouble(earningsMap['week_total']) ?? 0;
      final currency = (earningsMap['currency'] as String?) ?? 'NGN';

      if (!mounted) return;
      setState(() {
        _stats = DashboardStats(
          todayEarnings: todayEarnings,
          todayRides: todayRides,
          hoursOnline: onlineMinutes / 60,
          weekEarnings: weekTotal,
          weekRides: weekRides,
        );
        _currency = currency;
        _totalTrips = totalRides;
        _hasLoadedStats = true;
        _loadingStats = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _statsError = userFacingError(err);
        _loadingStats = false;
      });
    }
  }

  Future<void> _startPings() async {
    if (_lastKnownPosition != null) return;
    try {
      final broadcastService = context.read<LocationBroadcastService?>();
      if (broadcastService?.currentPosition != null) {
        _lastKnownPosition = broadcastService!.currentPosition;
        return;
      }
      final lastPos = await Geolocator.getLastKnownPosition();
      if (lastPos != null && mounted) {
        setState(() => _lastKnownPosition = lastPos);
      }
    } catch (_) {}
  }

  void _stopPings() {
    // No duplicate stream to cancel; LocationBroadcastService handles lifecycle
  }

  Future<void> _acceptOffer(Map<String, dynamic> offer) async {
    if (_acceptingId != null) return;
    final rideId = offer['id'];
    final parsedId = _readInt(rideId);
    if (parsedId == null) return;
    RingtoneService.stop();
    setState(() => _acceptingId = parsedId);
    final api = _apiClient(context.read<AuthStore>().token);
    try {
      final res = await api.post('/driver/accept', {'ride_id': parsedId});
      if (!mounted) return;
      await _loadOffers();
      if (!mounted) return;
      Map<String, dynamic>? ridePayload;
      if (res is Map && res['ride'] is Map) {
        ridePayload = safeMap(res['ride']);
      }
      if (!mounted) return;
      Navigator.pushNamed(
        context,
        '/nav',
        arguments: {
          'offer': offer,
          if (ridePayload != null) 'ride': ridePayload,
        },
      );
    } catch (err) {
      if (!mounted) return;
      final message = err.toString().toLowerCase().contains('already taken')
          ? 'This delivery was just taken by another rider.'
          : _friendlyError(err.toString());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    } finally {
      if (mounted) {
        setState(() => _acceptingId = null);
      }
    }
  }

  Future<void> _declineOffer(Map<String, dynamic> offer) async {
    final id = _readInt(offer['id']);
    if (id == null) return;

    // Optimistically remove from UI
    final remainingOffers =
        _offers.where((item) => _readInt(item['id']) != id).toList();
    setState(() {
      _offers = remainingOffers;
    });
    _syncOfferRingtone(remainingOffers, ringForNewOffers: false);
    RingtoneService.stop();

    final api = _apiClient(context.read<AuthStore>().token);
    try {
      await api.post('/driver/decline', {'ride_id': id});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Offer dismissed')),
        );
      }
    } catch (err) {
      debugPrint('Failed to decline ride on server: $err');
      // Even if server fails, we leave it dismissed locally until the next poll cycle
    }
  }

  Future<Position?> _ensurePosition() async {
    if (widget.positionProvider != null) {
      return widget.positionProvider!();
    }
    try {
      final broadcastService = context.read<LocationBroadcastService?>();
      if (broadcastService?.currentPosition != null) {
        _lastKnownPosition = broadcastService!.currentPosition;
        return _lastKnownPosition;
      }
    } catch (_) {}
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw 'Location service is OFF. Turn on GPS.';
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      throw 'Location permission denied.';
    }
    if (permission == LocationPermission.deniedForever) {
      throw 'Location denied forever. Enable it in phone settings.';
    }

    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.low,
      ),
    );
    _lastKnownPosition = position;
    return position;
  }

  String _offersPath(Position? position) {
    if (position == null) return '/driver/offers';
    final lat = position.latitude.toStringAsFixed(6);
    final lng = position.longitude.toStringAsFixed(6);
    return '/driver/offers?lat=$lat&lng=$lng';
  }

  ApiClient _apiClient(String? token) =>
      widget.apiClient ?? ApiClient(baseUrl: apiBase, authToken: token);

  String _friendlyError(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('not approved') ||
        lower.contains('not active') ||
        lower.contains('forbidden')) {
      // force user to onboarding status page
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Navigator.of(context).pushNamedAndRemoveUntil(
          '/onboarding/review',
          (route) => false,
        );
      });
      return 'Please complete rider onboarding to continue.';
    }
    return 'Failed to accept ride: $raw';
  }

  String get _onboardingStatus {
    final auth = context.read<AuthStore>();
    final rider = safeMap(auth.user?['driver']);
    return (rider['onboarding_status'] ?? 'pending_profile').toString();
  }

  bool get _canGoOnline => _onboardingStatus == 'approved';

  Future<void> _toggleOnline(bool value) async {
    if (!_canGoOnline) {
      setState(() {
        _onlineError = 'You can only go online after your account is approved.';
      });
      return;
    }

    final prevActive = _active ?? false;
    final prevOnline = _online ?? false;
    final authStore = context.read<AuthStore>();
    setState(() {
      _active = value;
      _online = value;
      _togglingOnline = true;
      _onlineError = null;
    });

    // Immediately inform location broadcast service
    try {
      context.read<LocationBroadcastService?>()?.setActive(value);
    } catch (_) {}

    final api = ApiService(token: authStore.token);
    try {
      await api.post('driver/online', {'active': value, 'online': value});
      try {
        await authStore.refreshProfile(baseUrl: ApiService.baseUrl);
        if (!mounted) return;
        final rider = safeMap(authStore.user?['driver']);
        setState(() {
          _active = rider['active'] == true || value;
          _online = (rider['online'] == true) || (rider['active'] == true) || value;
        });
      } catch (err) {
        // The online/active toggle itself already succeeded server-side;
        // keep the new state and just note that profile data may be stale.
        debugPrint('dashboard_screen: refreshProfile after toggle failed: $err');
      }
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _active = prevActive;
        _online = prevOnline;
      });
      try {
        context.read<LocationBroadcastService?>()?.setActive(prevActive);
      } catch (_) {}
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            userMessage(
              err,
              fallback: 'Unable to update status. Please try again.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _togglingOnline = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthStore>();
    final broadcastService = context.watch<LocationBroadcastService?>();
    final user = auth.user ?? <String, dynamic>{};
    final profile = safeMap(user['profile']);
    final rider = safeMap(user['driver']);
    final name =
        (profile['full_name'] ?? user['name'] ?? 'Rider').toString().trim();
    final rating = _readDouble(rider['rating']) ?? 0;
    final trips = _totalTrips;
    final isActive = _active ?? (rider['active'] == true);

    final permError = isActive ? broadcastService?.permissionError : null;
    final effectiveError = _onlineError ?? permError;
    final isPermForever = broadcastService?.isPermissionDeniedForever ?? false;

    // A rider is online when active and without GPS/location errors.
    final isOnline = isActive && (effectiveError == null);
    final canGoOnline = _canGoOnline;

    final headerSubtitle = !isActive
        ? 'You are currently Offline'
        : (isOnline
            ? 'You are currently Online'
            : 'Offline (Waiting for GPS/network)');

    return ResponsiveScaffold(
      body: Column(
        children: [
          PremiumHeader(
            title: 'Rider Dashboard',
            subtitle: headerSubtitle,
            onBack: null,
            actions: [
              IconButton(
                onPressed: () => unawaited(_reloadAll()),
                icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                tooltip: 'Refresh',
              ),
              Consumer<RiderBadgeStore>(
                builder: (context, badgeStore, _) {
                  final unread = badgeStore.unreadNotifications;
                  return IconButton(
                    onPressed: () => Navigator.pushNamed(context, '/notifications'),
                    icon: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        const Icon(Icons.notifications_outlined, color: Colors.white),
                        if (unread > 0)
                          Positioned(
                            right: -2,
                            top: -2,
                            child: Container(
                              padding: const EdgeInsets.all(3),
                              decoration: const BoxDecoration(
                                color: AppTheme.accent,
                                shape: BoxShape.circle,
                              ),
                              constraints: const BoxConstraints(minWidth: 14, minHeight: 14),
                              child: Center(
                                child: Text(
                                  unread > 99 ? '99+' : '$unread',
                                  style: const TextStyle(
                                    color: AppTheme.primary,
                                    fontSize: 8,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    tooltip: 'Notifications',
                  );
                },
              ),
            ],
            bottom: SlideUpItem(
              index: 0,
              child: _DashboardHeader(
                name: name,
                trips: trips,
                rating: rating,
                isActive: isActive,
                isOnline: isOnline,
                toggling: _togglingOnline,
                canGoOnline: canGoOnline,
                error: effectiveError,
                fixErrorLabel: permError != null ? (isPermForever ? 'Settings' : 'Grant') : null,
                onFixError: permError != null
                    ? () {
                        if (isPermForever) {
                          broadcastService?.openSettings();
                        } else {
                          broadcastService?.retryPermissions();
                        }
                      }
                    : null,
                onToggle: _toggleOnline,
              ),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _reloadAll,
              displacement: 20,
              color: AppTheme.primary,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 800),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                    children: [
                      SlideUpItem(
                          index: 2,
                          child: _SectionHeader(
                              title: "Today's Performance",
                              icon: Icons.analytics_rounded)),
                      const SizedBox(height: 12),
                      SlideUpItem(index: 3, child: _buildStatsSection()),
                      const SizedBox(height: 32),

                      // Offers section handles its own header and internal animations
                      _buildOffersSection(),
                      const SizedBox(height: 24),

                      SlideUpItem(
                          index: 8,
                          child: _SectionHeader(
                              title: "Weekly Summary",
                              icon: Icons.bar_chart_rounded)),
                      const SizedBox(height: 12),
                      SlideUpItem(index: 9, child: _buildWeekSection()),
                      const SizedBox(height: 24),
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

  Widget _buildStatsSection() {
    if (_loadingStats && !_hasLoadedStats) {
      return Column(
        children: [
          ShimmerLoader(height: 130, radius: AppTheme.rLg),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: ShimmerLoader(height: 100, radius: AppTheme.rLg)),
              const SizedBox(width: 12),
              Expanded(child: ShimmerLoader(height: 100, radius: AppTheme.rLg)),
            ],
          ),
        ],
      );
    }
    if (_statsError != null && !_hasLoadedStats) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NetworkErrorNotice(
            message: _statsError!,
            onRetry: () => unawaited(_loadStats()),
            onSignIn: isAuthError(_statsError)
                ? () => Navigator.pushNamed(context, '/login')
                : null,
          ),
        ],
      );
    }

    final content = LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth > 550;

        final heroCard = Container(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: AppTheme.secondary,
            borderRadius: BorderRadius.circular(28),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.2),
                blurRadius: 15,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color: AppTheme.primary.withValues(alpha: 0.3)),
                    ),
                    child: const Icon(Icons.account_balance_wallet_rounded,
                        color: AppTheme.primary, size: 24),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Text(
                      "NET EARNINGS",
                      style: TextStyle(
                        color: Colors.white60,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  formatMoney(_stats.todayEarnings, currency: '₦'),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 42,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -1.5,
                    height: 1,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Icon(Icons.auto_graph_rounded,
                      color: Color(0xFF4ADE80), size: 16),
                  const SizedBox(width: 8),
                  Text(
                    _stats.todayEarnings > 0
                        ? 'Your earnings are growing today!'
                        : 'Go online to start earning',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.7),
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );

        final deliveriesCard = _DashboardStatCard(
          label: 'Total Deliveries',
          value: _stats.todayRides.toString(),
          icon: Icons.inventory_2_rounded,
          accentColor: AppTheme.primary,
          subtitle: 'Today',
        );

        final timeCard = _DashboardStatCard(
          label: 'Hours Active',
          value: '${_stats.hoursOnline.toStringAsFixed(1)}h',
          icon: Icons.vibration_rounded,
          accentColor: AppTheme.accent,
          subtitle: 'Current session',
        );

        if (isWide) {
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 3, child: heroCard),
                const SizedBox(width: 16),
                Expanded(
                  flex: 2,
                  child: Column(
                    children: [
                      Expanded(child: deliveriesCard),
                      const SizedBox(height: 12),
                      Expanded(child: timeCard),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        return Column(
          children: [
            heroCard,
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: deliveriesCard),
                const SizedBox(width: 12),
                Expanded(child: timeCard),
              ],
            ),
          ],
        );
      },
    );
    if (_statsError == null) return content;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        NetworkErrorNotice(
          message: _statsError!,
          stale: true,
          onRetry: () => unawaited(_loadStats()),
          onSignIn: isAuthError(_statsError)
              ? () => Navigator.pushNamed(context, '/login')
              : null,
        ),
        const SizedBox(height: 12),
        content,
      ],
    );
  }

  Widget _buildOffersSection() {
    final header = SlideUpItem(
      index: 4,
      child: Row(
        children: [
          Expanded(
            child: _SectionHeader(
                title: 'New Delivery Requests',
                icon: Icons.move_to_inbox_rounded),
          ),
          IconButton(
            onPressed: _loadingOffers ? null : () => unawaited(_loadOffers()),
            icon: const Icon(Icons.refresh_rounded),
            color: AppTheme.primary,
            tooltip: 'Refresh offers',
          ),
        ],
      ),
    );

    final children = <Widget>[
      header,
      const SizedBox(height: 12),
    ];

    if (_loadingOffers && _offers.isEmpty) {
      children.addAll([
        ShimmerLoader(height: 160, radius: AppTheme.rLg),
        const SizedBox(height: 12),
        ShimmerLoader(height: 160, radius: AppTheme.rLg),
      ]);
    } else {
      if (_loadError != null) {
        children.add(NetworkErrorNotice(
          message: _loadError!,
          stale: _offers.isNotEmpty,
          onRetry: () => unawaited(_loadOffers()),
          onSignIn: isAuthError(_loadError)
              ? () => Navigator.pushNamed(context, '/login')
              : null,
        ));
        children.add(const SizedBox(height: 12));
      }
      if (_offers.isEmpty && _loadError == null) {
        children.add(
          SurfaceCard(
            padding: const EdgeInsets.all(18),
            child: const Text(
              'No offers right now. Stay online to receive new deliveries.',
              style: TextStyle(color: AppTheme.muted),
            ),
          ),
        );
      } else {
        for (var i = 0; i < _offers.length; i++) {
          final offer = _offers[i];
          children.add(Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: SlideUpItem(
              index: 5 + i,
              child: _RideOfferCard(
                offer: offer,
                currency: _currency,
                isProcessing: _acceptingId == _readInt(offer['id']),
                onAccept: () => _acceptOffer(offer),
                onDecline: () => _declineOffer(offer),
                onExpired: () => unawaited(_loadOffers()),
              ),
            ),
          ));
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }

  Widget _buildWeekSection() {
    final auth = context.read<AuthStore>();
    final rider = safeMap(auth.user?['driver']);
    final rating = _readDouble(rider['rating']) ?? 0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth > 550;

        if (_loadingStats && !_hasLoadedStats) {
          return SurfaceCard(
            padding: const EdgeInsets.all(20),
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: CircularProgressIndicator()),
            ),
          );
        }

        if (_statsError != null && !_hasLoadedStats) {
          return const SizedBox.shrink();
        }

        final revenueRow = _LabeledRow(
          icon: Icons.payments_rounded,
          label: 'Weekly Revenue',
          value: formatMoney(_stats.weekEarnings, currency: _currency),
          color: AppTheme.primary,
        );

        final taskRow = _LabeledRow(
          icon: Icons.shopping_bag_rounded,
          label: 'Completed Tasks',
          value: _stats.weekRides.toString(),
          color: AppTheme.primary,
        );

        final ratingRow = _LabeledRow(
          icon: Icons.stars_rounded,
          label: 'Rider Rating',
          value: rating == 0 ? '--' : rating.toStringAsFixed(1),
          color: AppTheme.accent,
        );

        if (isWide) {
          return SurfaceCard(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(child: revenueRow),
                  const VerticalDivider(width: 48, thickness: 1),
                  Expanded(child: taskRow),
                  const VerticalDivider(width: 48, thickness: 1),
                  Expanded(child: ratingRow),
                ],
              ),
            ),
          );
        }

        return SurfaceCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              revenueRow,
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Divider(height: 1),
              ),
              taskRow,
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Divider(height: 1),
              ),
              ratingRow,
            ],
          ),
        );
      },
    );
  }
}

class DashboardStats {
  final double todayEarnings;
  final int todayRides;
  final double hoursOnline;
  final double weekEarnings;
  final int weekRides;

  const DashboardStats({
    this.todayEarnings = 0,
    this.todayRides = 0,
    this.hoursOnline = 0,
    this.weekEarnings = 0,
    this.weekRides = 0,
  });
}

class _DashboardHeader extends StatelessWidget {
  final String name;
  final int trips;
  final double rating;
  final bool isActive;
  final bool isOnline;
  final bool toggling;
  final bool canGoOnline;
  final String? error;
  final String? fixErrorLabel;
  final VoidCallback? onFixError;
  final ValueChanged<bool> onToggle;

  const _DashboardHeader({
    required this.name,
    required this.trips,
    required this.rating,
    required this.isActive,
    required this.isOnline,
    required this.toggling,
    required this.canGoOnline,
    required this.error,
    this.fixErrorLabel,
    this.onFixError,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth > 550;

        final profileView = Row(
          children: [
            CircleAvatar(
              radius: 28,
              backgroundColor: AppTheme.primary.withValues(alpha: 0.1),
              child: Text(
                _initials(name),
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppTheme.primary,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 18,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$trips deliveries completed',
                    style: const TextStyle(color: AppTheme.muted),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFEF3C7)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.star_rounded,
                      color: Color(0xFFF59E0B), size: 18),
                  const SizedBox(width: 4),
                  Text(
                    rating == 0 ? 'New' : rating.toStringAsFixed(1),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFB45309),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );

        final statusBgColor = !isActive
            ? AppTheme.surfaceVariant
            : (isOnline
                ? AppTheme.primary.withValues(alpha: 0.12)
                : const Color(0xFFFEF3C7));

        final statusIconColor = !isActive
            ? AppTheme.muted
            : (isOnline ? AppTheme.primary : const Color(0xFFD97706));

        final statusIconData = !isActive
            ? Icons.power_settings_new_rounded
            : (isOnline ? Icons.navigation_rounded : Icons.location_off_rounded);

        final statusTitle = (isActive && isOnline) ? 'You are online' : 'You are offline';

        final statusSubtitle = !canGoOnline
            ? 'Account under review.'
            : (!isActive
                ? 'Go online to receive rides'
                : (isOnline ? 'Ready for rides' : 'Waiting for GPS or network connection'));

        final statusView = Row(
          children: [
            Container(
              decoration: BoxDecoration(
                color: statusBgColor,
                borderRadius: BorderRadius.circular(16),
              ),
              padding: const EdgeInsets.all(12),
              child: Icon(
                statusIconData,
                color: statusIconColor,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    statusTitle,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    statusSubtitle,
                    style: TextStyle(
                      color: (!isActive || isOnline) ? AppTheme.muted : const Color(0xFFD97706),
                    ),
                  ),
                ],
              ),
            ),
            Switch.adaptive(
              value: isActive,
              activeThumbColor: isOnline ? AppTheme.primary : const Color(0xFFD97706),
              onChanged:
                  (!canGoOnline || toggling) ? null : (val) => onToggle(val),
            ),
          ],
        );

        final errorView = error != null
            ? Container(
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.errorLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline,
                        color: AppTheme.error, size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        error!,
                        style: const TextStyle(
                            color: AppTheme.error, fontSize: 13),
                      ),
                    ),
                    if (onFixError != null) ...[
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: onFixError,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          backgroundColor: AppTheme.error.withValues(alpha: 0.1),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Text(
                          fixErrorLabel ?? 'Fix',
                          style: const TextStyle(
                            color: AppTheme.error,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              )
            : const SizedBox.shrink();

        if (isWide) {
          return SurfaceCard(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: Column(
              children: [
                IntrinsicHeight(
                  child: Row(
                    children: [
                      Expanded(child: profileView),
                      const VerticalDivider(width: 48, thickness: 1),
                      Expanded(child: statusView),
                    ],
                  ),
                ),
                if (error != null) errorView,
              ],
            ),
          );
        }

        return SurfaceCard(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          child: Column(
            children: [
              profileView,
              const SizedBox(height: 16),
              const Divider(height: 1),
              const SizedBox(height: 16),
              statusView,
              if (error != null) errorView,
            ],
          ),
        );
      },
    );
  }
}

class _DashboardStatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color? accentColor;
  final String? subtitle;

  const _DashboardStatCard({
    required this.label,
    required this.value,
    required this.icon,
    this.accentColor,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final accent = accentColor ?? AppTheme.primary;
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 4,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(20),
                    bottomLeft: Radius.circular(20),
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(icon, color: accent, size: 18),
                      ),
                      const SizedBox(height: 12),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          value,
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 26,
                            letterSpacing: -0.5,
                            height: 1,
                            color: AppTheme.text,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        label,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.muted,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: accent.withValues(alpha: 0.8),
                          ),
                        ),
                      ],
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

@visibleForTesting
class RideOfferCard extends StatefulWidget {
  final Map<String, dynamic> offer;
  final String currency;
  final bool isProcessing;
  final VoidCallback onAccept;
  final VoidCallback onDecline;
  final VoidCallback onExpired;

  const RideOfferCard({
    super.key,
    required this.offer,
    required this.currency,
    required this.isProcessing,
    required this.onAccept,
    required this.onDecline,
    required this.onExpired,
  });

  @override
  State<RideOfferCard> createState() => _RideOfferCardState();
}

typedef _RideOfferCard = RideOfferCard;

class _RideOfferCardState extends State<RideOfferCard> {
  Timer? _countdownTimer;
  late int _remainingSeconds;
  bool _expiredNotified = false;

  @override
  void initState() {
    super.initState();
    _remainingSeconds = _readRemainingSeconds(widget.offer);
    _startCountdown();
  }

  @override
  void didUpdateWidget(covariant _RideOfferCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_readInt(oldWidget.offer['id']) != _readInt(widget.offer['id']) ||
        oldWidget.offer['offer_expires_at'] !=
            widget.offer['offer_expires_at']) {
      _expiredNotified = false;
      _remainingSeconds = _readRemainingSeconds(widget.offer);
      _startCountdown();
    }
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    super.dispose();
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final next = _readRemainingSeconds(widget.offer);
      setState(() => _remainingSeconds = next);
      if (next <= 0 && !_expiredNotified) {
        _expiredNotified = true;
        widget.onExpired();
      }
    });
  }

  static int _readRemainingSeconds(Map<String, dynamic> offer) {
    final maxWindow = _readInt(offer['offer_window_seconds']) ?? 45;
    final safeMaxWindow = maxWindow < 0 ? 45 : maxWindow;
    final expiresAt = _parseDate(offer['offer_expires_at']);
    if (expiresAt != null) {
      return expiresAt.difference(DateTime.now()).inSeconds.clamp(0, safeMaxWindow);
    }
    return (_readInt(offer['offer_remaining_seconds']) ??
            _readInt(offer['eta_seconds']) ??
            45)
        .clamp(0, safeMaxWindow);
  }

  @override
  Widget build(BuildContext context) {
    final offer = widget.offer;
    final isMerchantOrder = offer['is_merchant_order'] == true;
    final merchantName = (offer['merchant_name'] ?? 'Merchant').toString();
    final merchantAddress = (offer['merchant_address'] ?? '').toString();
    final passenger = safeMap(offer['passenger']);
    final passengerName = (passenger['name'] ?? 'Customer').toString();
    final passengerRating = _readDouble(passenger['rating']);
    final pickup = (offer['pickup_address'] ?? 'Unknown pickup').toString();
    final dropoff =
        (offer['dropoff_address'] ?? 'Unknown destination').toString();
    final earnings = _readDouble(offer['estimated_earnings']) ??
        _readDouble(offer['total']) ??
        0;
    final distance = _readDouble(offer['distance_km']);
    final pickupDistance = _readDouble(offer['pickup_distance_km']);
    final offerWindowSeconds = _readInt(offer['offer_window_seconds']) ?? 45;
    final packageDescription =
        (offer['package_description'] ?? '').toString().trim();
    final packageWeightKg = _readDouble(offer['package_weight_kg']);
    final recipientName = (offer['recipient_name'] ?? '').toString().trim();
    final deliveryInstructions =
        (offer['delivery_instructions'] ?? '').toString().trim();
    final roundTrip = offer['round_trip'] == true;
    final isReadyImmediately = offer['is_ready_immediately'] == true;

    final recipientParts = <String>[];
    if (recipientName.isNotEmpty) recipientParts.add(recipientName);
    final recipientValue = recipientParts.join(' • ');

    String? weightLabel;
    if (packageWeightKg != null) {
      final decimals = packageWeightKg % 1 == 0 ? 0 : 1;
      weightLabel = '${packageWeightKg.toStringAsFixed(decimals)} kg';
    }

    final hasPackageDetails = packageDescription.isNotEmpty ||
        weightLabel != null ||
        recipientValue.isNotEmpty ||
        deliveryInstructions.isNotEmpty;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
            color: AppTheme.primary.withValues(alpha: 0.15), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: AppTheme.primary.withValues(alpha: 0.08),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header with Gradient Band
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  AppTheme.primary.withValues(alpha: 0.05),
                  Colors.transparent
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.flash_on_rounded,
                      color: AppTheme.primary, size: 16),
                ),
                const SizedBox(width: 8),
                const Text(
                  'NEW REQUEST',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    letterSpacing: 1.2,
                    color: AppTheme.primary,
                  ),
                ),
                const Spacer(),
                _OfferCountdownPill(
                  seconds: _remainingSeconds,
                  totalSeconds: offerWindowSeconds,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isReadyImmediately) ...[
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.success.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: AppTheme.success.withValues(alpha: 0.3)),
                    ),
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 2,
                      children: const [
                        Icon(Icons.bolt_rounded, size: 16, color: AppTheme.success),
                        Text(
                          'READY IMMEDIATELY',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.success,
                          ),
                        ),
                        Text(
                          'Immediate Pickup • No Kitchen Wait',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.success,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (roundTrip) ...[
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: const [
                        Icon(Icons.sync_alt, size: 14, color: AppTheme.primary),
                        SizedBox(width: 6),
                        Text(
                          'Round Trip Delivery',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                if (hasPackageDetails) ...[
                  const Text(
                    'Package Details',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: AppTheme.muted,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceVariant.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      children: [
                        if (packageDescription.isNotEmpty)
                          _OfferDetailRow(
                              label: 'Item', value: packageDescription),
                        if (weightLabel != null)
                          _OfferDetailRow(label: 'Weight', value: weightLabel),
                        if (recipientValue.isNotEmpty)
                          _OfferDetailRow(label: 'To', value: recipientValue),
                        if (deliveryInstructions.isNotEmpty)
                          _OfferDetailRow(
                              label: 'Notes', value: deliveryInstructions),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
                if (isMerchantOrder) ...[
                  Text(
                    'Merchant',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: AppTheme.muted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceVariant,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.store_rounded, size: 20, color: AppTheme.primary),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              merchantName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                            if (merchantAddress.isNotEmpty)
                              Text(
                                merchantAddress,
                                style: const TextStyle(
                                  color: AppTheme.muted,
                                  fontSize: 13,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ] else ...[
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 20,
                        backgroundColor: AppTheme.surfaceVariant,
                        child: Text(
                          _initials(passengerName),
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              passengerName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 15,
                              ),
                            ),
                            Row(
                              children: [
                                const Icon(Icons.star_rounded,
                                    color: Color(0xFFF59E0B), size: 14),
                                const SizedBox(width: 4),
                                Text(
                                  passengerRating == null
                                      ? 'New customer'
                                      : passengerRating.toStringAsFixed(1),
                                  style: const TextStyle(
                                      color: AppTheme.muted, fontSize: 13),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
                if (pickupDistance != null) ...[
                  _OfferDetailRow(
                    icon: Icons.near_me_rounded,
                    label: 'Pickup Distance',
                    // pickupDistance is straight-line km; apply the same 1.35
                    // road-distance factor and 2.5 min/km pace the passenger
                    // app's pickup ETA uses, so the two figures agree.
                    value: '${pickupDistance.toStringAsFixed(1)} km to pickup (~${(pickupDistance * 1.35 * 2.5).round().clamp(1, 99)} min)',
                  ),
                  const SizedBox(height: 12),
                ],
                _RideStopTile(
                  icon: Icons.my_location_rounded,
                  label: isMerchantOrder ? 'Merchant' : 'Pickup',
                  value: isMerchantOrder ? merchantAddress : pickup,
                  color: AppTheme.primary,
                ),
                const SizedBox(height: 8),
                _RideStopTile(
                  icon: Icons.location_on_rounded,
                  label: 'Dropoff',
                  value: dropoff,
                  color: Colors.deepPurple,
                ),
                const SizedBox(height: 20),
                const Divider(height: 1),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        color: AppTheme.tertiary,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'EST. EARNINGS',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.5,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            formatMoney(earnings, currency: widget.currency),
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 22,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const Text(
                          'DISTANCE',
                          style: TextStyle(
                            color: AppTheme.muted,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _formatDistance(distance),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 18,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextButton(
                        onPressed:
                            widget.isProcessing ? null : widget.onDecline,
                        style: TextButton.styleFrom(
                          foregroundColor: AppTheme.error,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: const Text('Decline',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 3,
                      child: ElevatedButton(
                        onPressed: widget.isProcessing || _remainingSeconds <= 0
                            ? null
                            : widget.onAccept,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        child: widget.isProcessing
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2.5, color: Colors.white),
                              )
                            : const Text(
                                'Accept Request',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 16),
                              ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OfferDetailRow extends StatelessWidget {
  const _OfferDetailRow({
    this.icon,
    required this.label,
    required this.value,
  });

  final IconData? icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16, color: AppTheme.primary),
            const SizedBox(width: 8),
          ],
          Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppTheme.muted,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _RideStopTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;
  const _RideStopTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      padding: const EdgeInsets.all(14),
      radius: AppTheme.rMd,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(color: AppTheme.muted)),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OfferCountdownPill extends StatelessWidget {
  final int seconds;
  final int totalSeconds;
  const _OfferCountdownPill({
    required this.seconds,
    required this.totalSeconds,
  });

  @override
  Widget build(BuildContext context) {
    final urgent = seconds <= 8;
    final progress =
        totalSeconds <= 0 ? 0.0 : (seconds / totalSeconds).clamp(0.0, 1.0);
    final background = urgent ? AppTheme.error : AppTheme.accent;
    final foreground = urgent ? Colors.white : AppTheme.text;

    return Semantics(
      label: 'Offer expires in $seconds seconds',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                value: progress,
                strokeWidth: 2.4,
                backgroundColor: foreground.withValues(alpha: 0.25),
                valueColor: AlwaysStoppedAnimation<Color>(foreground),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '${seconds}s left',
              style: TextStyle(
                color: foreground,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final IconData icon;
  const _SectionHeader({required this.title, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 20, color: AppTheme.primary),
        const SizedBox(width: 10),
        Text(
          title,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 18,
            letterSpacing: -0.5,
          ),
        ),
      ],
    );
  }
}

class _LabeledRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;
  const _LabeledRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: color, size: 18),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppTheme.muted,
            ),
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 16,
          ),
        ),
      ],
    );
  }
}

double? _readDouble(dynamic value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

double _riderEarnings(Map<String, dynamic> ride) {
  final explicit = _readDouble(ride['estimated_earnings']);
  if (explicit != null) return explicit;
  final fare = _readDouble(ride['fare']) ?? 0;
  return fare * 0.85;
}

int? _readInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

DateTime? _parseDate(dynamic value) {
  if (value is String) return DateTime.tryParse(value);
  return null;
}

String _initials(String value) {
  final parts =
      value.trim().split(RegExp('\\s+')).where((e) => e.isNotEmpty).toList();
  if (parts.isEmpty) {
    return value.isEmpty ? '?' : value[0].toUpperCase();
  }
  final first = parts[0][0];
  final second = parts.length > 1 ? parts[1][0] : '';
  return (first + second).toUpperCase();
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

String _formatDistance(double? value) {
  if (value == null) return '--';
  final decimals = value % 1 == 0 ? 0 : 1;
  return '${value.toStringAsFixed(decimals)} km';
}
