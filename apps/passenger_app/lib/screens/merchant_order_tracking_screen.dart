import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:core/api_client.dart';
import 'package:core/config.dart';
import 'package:core/map/route_layer.dart';
import 'package:core/models/merchant_order.dart';
import 'package:core/services/directions_service.dart';
import 'package:core/services/polling.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/map/shared_map_view.dart';
import 'package:core/auth_store.dart';
import 'package:core/socket_service.dart';
import 'package:core/utils/error_message.dart';
import 'package:core/utils/money.dart';

import '../api_config.dart';
import '../providers/order_state_notifier.dart';
import '../utils/rider_assignment_timing.dart';

class MerchantOrderTrackingScreen extends StatefulWidget {
  final ApiClient? apiClient;
  const MerchantOrderTrackingScreen({super.key, this.apiClient});

  @override
  State<MerchantOrderTrackingScreen> createState() =>
      _MerchantOrderTrackingScreenState();
}

class _MerchantOrderTrackingScreenState
    extends State<MerchantOrderTrackingScreen> with TickerProviderStateMixin {
  // Either an int order id or a String group_reference — both resolve to the same order via
  // GET /merchant-orders/{id}, which accepts either.
  dynamic _orderId;
  MerchantOrder? _order;
  List<MerchantOrder> _groupOrders = const [];
  Poller<MerchantOrder>? _poller;
  String? _socketChannel;
  Timer? _countdownTimer;
  Duration _remaining = Duration.zero;
  Duration _cancelRemaining = Duration.zero;
  DateTime? _riderWaitStartedAt;
  DateTime? _lastResentAt;
  int _unassignedRiderSeconds = 0;
  bool _resendingRide = false;
  String? _error;
  late AnimationController _pulseCtrl;
  Set<Marker> _markers = {};
  Set<Polyline> _routePolylines = const {};
  bool _drawingRoute = false;
  LatLng? _lastRouteOrigin;
  LatLng? _lastRouteDest;
  OrderStateNotifier? _orderStateNotifier;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _orderStateNotifier ??= context.read<OrderStateNotifier?>();
    _orderStateNotifier?.pausePolling();
    if (_orderId != null) return;
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is int || args is String) {
      _orderId = args;
      _initPoller();
      _initSocket();
    } else if (args is MerchantOrder) {
      _orderId = args.id;
      _order = args;
      _updateMapMarkers(args);
      _startCountdown(args);
      _initPoller();
      _initSocket();
    } else if (args is Map) {
      _orderId = args['id'] ?? args['order_id'];
      try {
        _order = MerchantOrder.fromJson(Map<String, dynamic>.from(args));
        _updateMapMarkers(_order!);
        _startCountdown(_order!);
      } catch (_) {}
      _initPoller();
      _initSocket();
    } else {
      setState(() => _error = 'No order was specified for this page.');
    }
  }

  void _initSocket() {
    final auth = context.read<AuthStore>();
    final token = auth.token;
    final userId = auth.user?['id']?.toString();
    if (token == null || userId == null || _socketChannel != null) return;
    _socketChannel = 'passenger.$userId';
    SocketService.I.setAuthToken(token);
    unawaited(
      SocketService.I.subscribePrivate(
        _socketChannel!,
        _handleSocketEvent,
      ),
    );
  }

  void _handleSocketEvent(String event, dynamic rawPayload) {
    if (!mounted) return;
    final payload = (rawPayload is Map)
        ? Map<String, dynamic>.from(rawPayload)
        : const <String, dynamic>{};
    final normalized = event.replaceAll('App\\Events\\', '');
    if (normalized == 'DriverLocationUpdated') {
      final rideId = _order?.ride?['id']?.toString();
      final targetRide = payload['ride_id']?.toString() ??
          (payload['ride'] is Map ? payload['ride']['id']?.toString() : null);
      if (rideId != null && (targetRide == null || targetRide == rideId)) {
        final loc = payload['driver_location'] is Map
            ? Map<String, dynamic>.from(payload['driver_location'])
            : payload;
        final lat = double.tryParse(loc['lat']?.toString() ?? '');
        final lng = double.tryParse(loc['lng']?.toString() ?? '');
        if (lat != null && lng != null) {
          final updatedMarkers = Set<Marker>.from(_markers);
          updatedMarkers.removeWhere((m) => m.markerId.value == 'driver');
          updatedMarkers.add(
            Marker(
              markerId: const MarkerId('driver'),
              position: LatLng(lat, lng),
              infoWindow: const InfoWindow(title: 'Courier'),
              icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
            ),
          );
          setState(() => _markers = updatedMarkers);
        }
      }
    } else if (normalized == 'RideStatusUpdated' ||
        normalized == 'MerchantOrderStatusUpdated') {
      _poller?.start(runImmediately: true);
    }
  }

  ApiClient _apiClient(String? token) =>
      widget.apiClient ?? ApiClient(baseUrl: apiBase, authToken: token);

  void _initPoller() {
    if (_orderId == null) return;
    final token = context.read<AuthStore>().token;

    _poller = Poller<MerchantOrder>(
      fn: () async {
        final api = _apiClient(token);
        final response = await api.get('/merchant-orders/$_orderId');
        final data = response['order'] ?? response;
        if (response is Map && response['group_orders'] is List && mounted) {
          final groupList = (response['group_orders'] as List)
              .whereType<Map>()
              .map((g) => MerchantOrder.fromJson(Map<String, dynamic>.from(g)))
              .toList();
          setState(() {
            _groupOrders = groupList;
          });
        }
        final Map<String, dynamic> orderMap =
            data is Map ? Map<String, dynamic>.from(data) : {};
        if (response is Map) {
          if (orderMap['verification_code'] == null &&
              response['verification_code'] != null) {
            orderMap['verification_code'] = response['verification_code'];
          }
          if (orderMap['ride'] == null && response['ride'] != null) {
            orderMap['ride'] = response['ride'];
          }
        }
        return MerchantOrder.fromJson(orderMap);
      },
      onData: (data) {
        setState(() {
          _order = data;
          _error = null;
          _updateMapMarkers(data);
        });
        _startCountdown(data);
        _orderStateNotifier?.updateOrder(data);
      },
      onError: (error, _) {
        if (_order != null) return; // keep showing stale data over a blip
        if (!mounted) return;
        setState(() => _error = userFacingError(error));
      },
      interval: const Duration(seconds: 5),
    );
    _poller!.start(runImmediately: true);
  }

  bool _isRiderAssigned(MerchantOrder order) {
    if (order.ride == null) return false;
    final ride = order.ride!;
    final status = ride['status']?.toString().toLowerCase();
    if (status == 'cancelled' || status == 'canceled') return false;

    final driver = ride['driver'] is Map ? ride['driver'] as Map : null;
    final driverName = ride['driver_name']?.toString() ??
        driver?['name']?.toString() ??
        driver?['full_name']?.toString();
    final driverId = ride['driver_id'] ?? driver?['id'];

    final hasDriver = driverId != null ||
        (driverName != null &&
            driverName.trim().isNotEmpty &&
            driverName.trim() != 'Assigned Courier' &&
            driverName.trim() != 'Courier');

    const assignedStatuses = {
      'accepted',
      'enroute_pickup',
      'arrived_pickup',
      'arrived',
      'picked_up',
      'in_progress',
      'started',
      'active',
      'on_trip',
      'enroute_dropoff',
      'delivered',
      'completed',
    };
    return hasDriver && (status == null || assignedStatuses.contains(status));
  }

  bool _isWaitingForRider(MerchantOrder order) {
    final isTerminal = order.status == MerchantOrderStatus.cancelled ||
        order.status == MerchantOrderStatus.declined ||
        order.status == MerchantOrderStatus.delivered;
    if (isTerminal) return false;
    if (_isOrderPayable(order)) return false;
    final rideInitiated = order.hasActiveRide ||
        order.ride != null ||
        order.status == MerchantOrderStatus.readyForPickup ||
        (order.status == MerchantOrderStatus.preparing && order.isReadyImmediately);
    return rideInitiated && !_isRiderAssigned(order);
  }

  void _startCountdown(MerchantOrder order) {
    _countdownTimer?.cancel();

    DateTime? readyAt;
    if (order.status == MerchantOrderStatus.preparing &&
        order.confirmedAt != null &&
        order.estimatedPrepMinutes != null &&
        order.estimatedPrepMinutes! > 0) {
      readyAt = order.confirmedAt!
          .add(Duration(minutes: order.estimatedPrepMinutes!));
    } else {
      _remaining = Duration.zero;
    }

    DateTime? cancelDeadline;
    if (order.status == MerchantOrderStatus.pending) {
      cancelDeadline =
          order.createdAt.toUtc().add(const Duration(minutes: 2));
      final cancelDiff = cancelDeadline.difference(DateTime.now().toUtc());
      _cancelRemaining = cancelDiff.isNegative ? Duration.zero : cancelDiff;
    }

    final waitingForRider = _isWaitingForRider(order);
    if (waitingForRider) {
      final rideCreatedAtStr = order.ride?['created_at']?.toString();
      final rideCreatedAt = rideCreatedAtStr != null
          ? DateTime.tryParse(rideCreatedAtStr)
          : null;
      _riderWaitStartedAt ??=
          rideCreatedAt ?? order.confirmedAt ?? order.createdAt;
      _unassignedRiderSeconds =
          RiderAssignmentTiming.calculateElapsedSeconds(
        startedAt: _riderWaitStartedAt,
        lastResentAt: _lastResentAt,
        localElapsedSeconds: _unassignedRiderSeconds,
      );
    }

    if (readyAt == null && cancelDeadline == null && !waitingForRider) return;

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final now = DateTime.now().toUtc();
      setState(() {
        if (readyAt != null) {
          final rem = readyAt.difference(now);
          _remaining = rem.isNegative ? Duration.zero : rem;
        }
        if (cancelDeadline != null) {
          final cancelRem = cancelDeadline.difference(now);
          _cancelRemaining = cancelRem.isNegative ? Duration.zero : cancelRem;
        }
        if (waitingForRider) {
          _unassignedRiderSeconds =
              RiderAssignmentTiming.calculateElapsedSeconds(
            startedAt: _riderWaitStartedAt,
            lastResentAt: _lastResentAt,
            localElapsedSeconds: _unassignedRiderSeconds + 1,
            now: now,
          );
        }
      });
    });
  }

  void _updateMapMarkers(MerchantOrder order) {
    final newMarkers = <Marker>{};

    // Merchant marker
    final mLat = double.tryParse(order.ride?['pickup_lat']?.toString() ?? '');
    final mLng = double.tryParse(order.ride?['pickup_lng']?.toString() ?? '');
    if (mLat != null && mLng != null) {
      newMarkers.add(
        Marker(
          markerId: const MarkerId('merchant'),
          position: LatLng(mLat, mLng),
          infoWindow: InfoWindow(title: order.merchantName),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
        ),
      );
    }

    // Dropoff / destination marker
    final dLat = double.tryParse(order.ride?['dropoff_lat']?.toString() ?? '');
    final dLng = double.tryParse(order.ride?['dropoff_lng']?.toString() ?? '');
    if (dLat != null && dLng != null) {
      newMarkers.add(
        Marker(
          markerId: const MarkerId('delivery'),
          position: LatLng(dLat, dLng),
          infoWindow: const InfoWindow(title: 'Delivery Address'),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange),
        ),
      );
    }

    // Driver marker (if active ride)
    final driverLat = double.tryParse(order.ride?['driver_lat']?.toString() ?? '') ??
        double.tryParse(order.ride?['driver_location']?['lat']?.toString() ?? '') ??
        double.tryParse(order.ride?['driver']?['lat']?.toString() ?? '');
    final driverLng = double.tryParse(order.ride?['driver_lng']?.toString() ?? '') ??
        double.tryParse(order.ride?['driver_location']?['lng']?.toString() ?? '') ??
        double.tryParse(order.ride?['driver']?['lng']?.toString() ?? '');
    if (driverLat != null && driverLng != null) {
      newMarkers.add(
        Marker(
          markerId: const MarkerId('driver'),
          position: LatLng(driverLat, driverLng),
          infoWindow: const InfoWindow(title: 'Courier'),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
        ),
      );
    } else {
      // This poll's payload didn't carry a driver location (e.g. the cache entry briefly
      // expired between pings) — keep whatever marker a live socket update or an earlier poll
      // already placed, rather than making the courier disappear from the map every 5 seconds.
      for (final marker in _markers) {
        if (marker.markerId.value == 'driver') {
          newMarkers.add(marker);
          break;
        }
      }
    }

    setState(() => _markers = newMarkers);

    // Fetch and render delivery route polyline (store/courier to customer)
    final origLat = driverLat ?? mLat;
    final origLng = driverLng ?? mLng;
    if (origLat != null && origLng != null && dLat != null && dLng != null) {
      unawaited(_fetchRoutePolyline(
        originLat: origLat,
        originLng: origLng,
        destLat: dLat,
        destLng: dLng,
      ));
    }
  }

  Future<void> _fetchRoutePolyline({
    required double originLat,
    required double originLng,
    required double destLat,
    required double destLng,
  }) async {
    if (_drawingRoute) return;
    final origin = LatLng(originLat, originLng);
    final dest = LatLng(destLat, destLng);
    if (_lastRouteOrigin != null &&
        _lastRouteDest != null &&
        (_lastRouteOrigin!.latitude - origin.latitude).abs() < 0.0002 &&
        (_lastRouteOrigin!.longitude - origin.longitude).abs() < 0.0002 &&
        (_lastRouteDest!.latitude - dest.latitude).abs() < 0.0002 &&
        (_lastRouteDest!.longitude - dest.longitude).abs() < 0.0002) {
      return;
    }
    final key = CoreConfig.googleMapsApiKey;
    if (key.isEmpty) return;

    _drawingRoute = true;
    _lastRouteOrigin = origin;
    _lastRouteDest = dest;
    try {
      final svc = DirectionsService(key);
      final res = await svc.getRoute(
        fromLon: originLng,
        fromLat: originLat,
        toLon: destLng,
        toLat: destLat,
      );
      final overlay = RouteLayer.buildRoute(res.coordinates);
      if (mounted) {
        setState(() {
          _routePolylines = overlay.polylines;
        });
      }
    } catch (_) {
      // Degrade gracefully without route line
    } finally {
      _drawingRoute = false;
    }
  }

  @override
  void dispose() {
    _poller?.stop();
    _countdownTimer?.cancel();
    _pulseCtrl.dispose();
    _orderStateNotifier?.resumePolling();
    if (_socketChannel != null) {
      unawaited(SocketService.I.unsubscribePrivate(_socketChannel!));
    }
    super.dispose();
  }


  Future<void> _cancelOrder() async {
    if (_order == null) return;
    final overdue = _order!.status == MerchantOrderStatus.preparing;
    final windowPassed = _cancelRemaining == Duration.zero;
    final unassigned5Min = _isWaitingForRider(_order!) &&
        RiderAssignmentTiming.canCancel(_unassignedRiderSeconds);

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel Order?'),
        content: Text(
          unassigned5Min
              ? 'No rider was assigned within 5 minutes. Do you want to cancel this request?'
              : overdue
              ? 'The store is taking much longer than expected. If you cancel, your payment is refunded to the card or account you paid with.'
              : windowPassed
              ? 'The 2-minute free cancellation window has passed. The vendor may have already begun preparing your order. Do you still want to cancel?'
              : 'Are you sure you want to cancel this order?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('No'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.error),
            child: const Text('Yes, Cancel'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    try {
      final token = context.read<AuthStore>().token;
      final api = _apiClient(token);
      final rideId = _order!.ride?['id'] ?? _order!.rideId;
      if (rideId != null) {
        try {
          await api.post('/rides/$rideId/cancel', {'ride_id': rideId});
        } catch (_) {}
      }
      await api.post('/merchant-orders/${_order!.id}/cancel', {});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Order has been cancelled')),
        );
        _poller?.start(runImmediately: true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(userMessage(e, fallback: 'Unable to cancel order right now.'))),
        );
      }
    }
  }

  Future<void> _resendRideRequest() async {
    if (_resendingRide || _order == null) return;
    setState(() => _resendingRide = true);
    try {
      final token = context.read<AuthStore>().token;
      final api = _apiClient(token);
      final rideId = _order!.ride?['id'] ?? _order!.rideId;
      if (rideId != null) {
        try {
          await api.post('/rides/$rideId/retry-match', {'ride_id': rideId});
        } catch (_) {
          await api.post('/merchant-orders/${_order!.id}/dispatch', {});
        }
      } else {
        await api.post('/merchant-orders/${_order!.id}/dispatch', {});
      }

      _lastResentAt = DateTime.now();
      _unassignedRiderSeconds = 0;
      _poller?.start(runImmediately: true);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Ride request resent. Searching for nearby riders...'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        _poller?.start(runImmediately: true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              userMessage(e, fallback: 'Ride request resent. Refreshing status...'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _resendingRide = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_order == null) {
      return Scaffold(
        backgroundColor: AppTheme.bg,
        appBar: AppBar(
          title: const Text('Order Status'),
          backgroundColor: Colors.white,
          foregroundColor: AppTheme.text,
          elevation: 0,
        ),
        body: _error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: NetworkErrorNotice(
                    message: _error!,
                    onRetry: () {
                      setState(() => _error = null);
                      _initPoller();
                    },
                    onSignIn: isAuthError(_error)
                        ? () => Navigator.pushNamed(context, '/login')
                        : null,
                  ),
                ),
              )
            : const Center(child: CircularProgressIndicator()),
      );
    }

    final order = _order!;
    final center = _markers.isNotEmpty
        ? _markers.first.position
        : const LatLng(6.5244, 3.3792);

    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: Stack(
        children: [
          // Map Background
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: MediaQuery.of(context).size.height * 0.45,
            child: SharedMapView(
              center: center,
              zoom: 14.0,
              markers: _markers,
              polylines: _routePolylines,
            ),
          ),

          // Top Header over Map
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            left: 16,
            right: 16,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  icon: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: AppTheme.shadowSm,
                    ),
                    child: const Icon(
                      Icons.arrow_back_ios_new_rounded,
                      color: AppTheme.text,
                      size: 18,
                    ),
                  ),
                  onPressed: () => Navigator.pop(context),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: AppTheme.shadowSm,
                  ),
                  child: Row(
                    children: [
                      const PulsingDot(color: AppTheme.primary, size: 8),
                      const SizedBox(width: 8),
                      Text(
                        'Order #${order.id}',
                        style: GoogleFonts.inter(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          color: AppTheme.text,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Draggable Bottom Sheet
          DraggableScrollableSheet(
            initialChildSize: 0.60,
            minChildSize: 0.45,
            maxChildSize: 0.92,
            builder: (context, scrollController) {
              return Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(AppTheme.rXl),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.12),
                      blurRadius: 24,
                      offset: const Offset(0, -6),
                    ),
                  ],
                ),
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                  children: [
                    const SheetHandle(),
                    _buildStatusBanner(order),
                    if (order.requiresPrescription) ...[
                      const SizedBox(height: 12),
                      _buildPrescriptionReviewBanner(order),
                    ],
                    const SizedBox(height: 16),
                    if (order.status == MerchantOrderStatus.preparing &&
                        _remaining > Duration.zero) ...[
                      _buildPrepCountdown(),
                      const SizedBox(height: 16),
                    ],
                    if (order.hasActiveRide && _isRiderAssigned(order)) ...[
                      _buildDriverCard(order),
                      const SizedBox(height: 16),
                    ],
                    if (_isWaitingForRider(order)) ...[
                      _buildUnassignedRiderCard(order),
                      const SizedBox(height: 16),
                    ],
                    if (_effectiveVerificationCode(order) != null) ...[
                      _buildDeliveryCodeCard(_effectiveVerificationCode(order)!),
                      const SizedBox(height: 16),
                    ],
                    if (_groupOrders.length > 1) ...[
                      _buildGroupOrdersList(),
                      const SizedBox(height: 16),
                    ],
                    _buildOrderDetailsCard(order),
                    const SizedBox(height: 16),
                    if (_isOrderPayable(order)) ...[
                      ElevatedButton.icon(
                        onPressed: () async {
                          if (!_isOrderPayable(order)) return;
                          final authUrl = _getAuthorizationUrl(order);
                          final url = authUrl != null ? Uri.tryParse(authUrl) : null;
                          if (url != null) await launchUrl(url, mode: LaunchMode.externalApplication);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppTheme.rMd),
                          ),
                        ),
                        icon: const Icon(Icons.payment_rounded, size: 18),
                        label: const Text('Complete Payment', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if ((order.status == MerchantOrderStatus.pending ||
                            (order.status == MerchantOrderStatus.preparing &&
                                order.isOverdue)) &&
                        !_isWaitingForRider(order)) ...[
                      OutlinedButton(
                        onPressed: _cancelOrder,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppTheme.error,
                          side: const BorderSide(color: AppTheme.error),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppTheme.rMd),
                          ),
                        ),
                        child: Text(
                          order.status == MerchantOrderStatus.preparing
                              ? 'Cancel and refund to wallet'
                              : _cancelRemaining > Duration.zero
                              ? 'Cancel Order (${_cancelRemaining.inMinutes}:${(_cancelRemaining.inSeconds % 60).toString().padLeft(2, '0')} free window)'
                              : 'Cancel Order',
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  String? _getAuthorizationUrl(MerchantOrder order) {
    if (order.authorizationUrl != null && order.authorizationUrl!.isNotEmpty) {
      return order.authorizationUrl;
    }
    for (final o in _groupOrders) {
      if (o.authorizationUrl != null && o.authorizationUrl!.isNotEmpty) {
        return o.authorizationUrl;
      }
    }
    return null;
  }

  bool _isOrderPayable(MerchantOrder order) {
    if (order.isPaid) return false;
    final authUrl = _getAuthorizationUrl(order);
    if (authUrl == null || authUrl.isEmpty) return false;

    // A cancelled or declined order can NEVER be paid
    if (order.status == MerchantOrderStatus.cancelled ||
        order.status == MerchantOrderStatus.declined ||
        order.acceptanceStatus == 'declined' ||
        order.acceptanceStatus == 'cancelled') {
      return false;
    }

    // Must be in pending or confirmed stage
    if (order.status != MerchantOrderStatus.pending &&
        order.status != MerchantOrderStatus.confirmed) {
      return false;
    }

    if (_groupOrders.isNotEmpty) {
      // If any store in the group cancelled or declined, cannot pay
      final hasCancelled = _groupOrders.any((o) =>
          o.status == MerchantOrderStatus.cancelled ||
          o.status == MerchantOrderStatus.declined ||
          o.acceptanceStatus == 'declined' ||
          o.acceptanceStatus == 'cancelled');
      if (hasCancelled) return false;

      // If any store is still awaiting acceptance, cannot pay yet
      final anyPending = _groupOrders.any((o) => o.isPendingAcceptance);
      if (anyPending) return false;

      // All stores must be accepted
      final allAccepted = _groupOrders.every(
          (o) => o.acceptanceStatus == 'accepted' || !o.acceptanceRequired);
      if (!allAccepted) return false;
    } else {
      if (order.isPendingAcceptance) return false;
      if (order.acceptanceRequired && order.acceptanceStatus != 'accepted') {
        return false;
      }
    }

    return true;
  }

  Widget _buildStatusBanner(MerchantOrder order) {
    final anyPendingAcceptance = _groupOrders.isNotEmpty
        ? _groupOrders.any((o) => o.isPendingAcceptance)
        : order.isPendingAcceptance;
    final isPayable = _isOrderPayable(order);

    final statusText = switch (order.status) {
      MerchantOrderStatus.pending => anyPendingAcceptance
          ? 'Awaiting Merchant Approval'
          : isPayable
              ? 'Payment Required'
              : 'Order Placed',
      MerchantOrderStatus.confirmed => isPayable ? 'Payment Required' : 'Confirmed by Vendor',
      MerchantOrderStatus.preparing => order.isReadyImmediately
          ? 'Confirmed • Ready for Pickup'
          : order.isOverdue
              ? 'Waiting for the store'
              : 'Preparing your items',
      MerchantOrderStatus.readyForPickup => 'Ready for Pickup',
      MerchantOrderStatus.pickedUp => 'Courier is on the way!',
      MerchantOrderStatus.delivered => 'Delivered! Enjoy your meal',
      MerchantOrderStatus.cancelled => 'Order Cancelled',
      MerchantOrderStatus.declined => 'Order Declined',
    };

    final hasUnreadySiblings = _groupOrders.any((o) =>
        o.id != order.id &&
        o.status != MerchantOrderStatus.readyForPickup &&
        o.status != MerchantOrderStatus.pickedUp &&
        o.status != MerchantOrderStatus.delivered &&
        o.status != MerchantOrderStatus.cancelled &&
        o.status != MerchantOrderStatus.declined);

    final subtitle = switch (order.status) {
      MerchantOrderStatus.pending => anyPendingAcceptance
          ? (_groupOrders.length > 1
              ? 'Merchants are reviewing your order'
              : '${order.merchantName} is reviewing your order')
          : isPayable
              ? 'Tap to complete payment and start your order'
              : 'Waiting for ${order.merchantName} to accept',
      MerchantOrderStatus.confirmed => isPayable
          ? 'Tap to complete payment and start your order'
          : '${order.merchantName} is getting ready',
      MerchantOrderStatus.preparing => order.isReadyImmediately
          ? 'Items ready immediately for rider pickup'
          : 'Estimated prep: ${order.estimatedPrepMinutes ?? 20}m',
      MerchantOrderStatus.readyForPickup => hasUnreadySiblings
          ? 'Ready for pickup • Waiting for other store to finish'
          : 'Waiting for courier assignment',
      MerchantOrderStatus.pickedUp => 'Arriving at ${order.deliveryAddress}',
      MerchantOrderStatus.delivered => 'Thank you for ordering with Caplog!',
      MerchantOrderStatus.cancelled => 'This order was cancelled.',
      MerchantOrderStatus.declined => 'The vendor declined this order.',
    };

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.primarySoft,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.primary,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.delivery_dining_rounded,
              color: Colors.white,
              size: 28,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  statusText,
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.primaryDark,
                  ),
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPrescriptionReviewBanner(MerchantOrder order) {
    final (color, icon, title, subtitle) = switch (order.prescriptionStatus) {
      'approved' => (
          AppTheme.success,
          Icons.check_circle_rounded,
          'Prescription Approved',
          order.pharmacistNotes?.isNotEmpty == true
              ? 'Pharmacist note: ${order.pharmacistNotes}'
              : 'Your prescription has been verified.',
        ),
      'rejected' => (
          AppTheme.error,
          Icons.cancel_rounded,
          'Prescription Rejected',
          order.pharmacistNotes?.isNotEmpty == true
              ? order.pharmacistNotes!
              : 'Your prescription was not accepted. Please contact support.',
        ),
      _ => (
          AppTheme.warning,
          Icons.lock_clock_rounded,
          'Prescription Under Review',
          'The pharmacist is reviewing your prescription. Your order will proceed once it is approved.',
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppTheme.rMd),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: AppTheme.text,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPrepCountdown() {
    final mins = _remaining.inMinutes;
    final secs = _remaining.inSeconds % 60;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        border: Border.all(color: AppTheme.borderLight),
        boxShadow: AppTheme.shadowSm,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              const Icon(Icons.timer_outlined, color: AppTheme.primary, size: 22),
              const SizedBox(width: 10),
              Text(
                'Estimated Prep Time',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  color: AppTheme.text,
                ),
              ),
            ],
          ),
          Text(
            '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}',
            style: GoogleFonts.inter(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: AppTheme.primary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUnassignedRiderCard(MerchantOrder order) {
    final canResend = RiderAssignmentTiming.canResend(_unassignedRiderSeconds);
    final canCancel = RiderAssignmentTiming.canCancel(_unassignedRiderSeconds);
    final resendRemaining =
        RiderAssignmentTiming.remainingUntilResend(_unassignedRiderSeconds);
    final cancelRemaining =
        RiderAssignmentTiming.remainingUntilCancel(_unassignedRiderSeconds);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        border: Border.all(color: AppTheme.borderLight),
        boxShadow: AppTheme.shadowSm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.primarySoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.delivery_dining_outlined,
                  color: AppTheme.primary,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Matching with a courier',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Nearby riders are being notified',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: AppTheme.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (canResend) ...[
            ElevatedButton.icon(
              key: const Key('resend_ride_request_button'),
              onPressed: _resendingRide ? null : _resendRideRequest,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.rMd),
                ),
              ),
              icon: _resendingRide
                  ? const SizedBox(
                      height: 16,
                      width: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.refresh_rounded, size: 18),
              label: Text(
                _resendingRide ? 'Resending request...' : 'Resend ride request',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ] else ...[
            Container(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
              decoration: BoxDecoration(
                color: AppTheme.surfaceSubtle,
                borderRadius: BorderRadius.circular(AppTheme.rMd),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Resend request available in ${RiderAssignmentTiming.formatDuration(resendRemaining)}',
                    style: const TextStyle(fontSize: 12, color: AppTheme.muted),
                  ),
                ],
              ),
            ),
          ],
          if (canCancel) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('cancel_ride_request_button'),
              onPressed: _cancelOrder,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.error,
                side: const BorderSide(color: AppTheme.error),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.rMd),
                ),
              ),
              icon: const Icon(Icons.close, size: 18),
              label: const Text(
                'Cancel request',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ] else ...[
            const SizedBox(height: 6),
            Text(
              'Cancel request button available in ${RiderAssignmentTiming.formatDuration(cancelRemaining)}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, color: AppTheme.muted),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDriverCard(MerchantOrder order) {
    final driverName = order.ride?['driver_name']?.toString() ??
        order.ride?['driver']?['name']?.toString() ??
        'Assigned Courier';
    final driverPhone = (order.ride?['driver_phone'] ??
            order.ride?['driver']?['phone'])
        ?.toString();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppTheme.primary, AppTheme.primaryDark],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        boxShadow: AppTheme.shadowSm,
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.2),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.directions_bike_rounded,
              color: Colors.white,
              size: 24,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  driverName,
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                Text(
                  'Delivering your order',
                  style: GoogleFonts.inter(
                    color: Colors.white70,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (driverPhone != null && driverPhone.isNotEmpty)
            IconButton(
              icon: Container(
                padding: const EdgeInsets.all(8),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.phone_rounded,
                  color: AppTheme.primary,
                  size: 18,
                ),
              ),
              onPressed: () => launchUrl(Uri.parse('tel:$driverPhone')),
            ),
        ],
      ),
    );
  }

  String? _effectiveVerificationCode(MerchantOrder order) {
    if (order.status == MerchantOrderStatus.cancelled ||
        order.status == MerchantOrderStatus.declined) {
      return null;
    }
    final direct = order.activeVerificationCode;
    if (direct != null && direct.isNotEmpty) return direct;

    for (final groupOrder in _groupOrders) {
      final code = groupOrder.activeVerificationCode;
      if (code != null && code.isNotEmpty) return code;
    }
    return null;
  }

  Widget _buildDeliveryCodeCard(String code) {
    return Container(
      key: const Key('merchant_delivery_verification_code_card'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppTheme.secondary.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        border: Border.all(
          color: AppTheme.secondary.withValues(alpha: 0.15),
          width: 1.2,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.secondary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.shield_outlined,
                  color: AppTheme.secondary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'DELIVERY CODE',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.secondary,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Share with courier upon delivery',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      color: AppTheme.muted,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ],
          ),
          InkWell(
            key: const Key('merchant_delivery_verification_code_copy_button'),
            onTap: () {
              Clipboard.setData(ClipboardData(text: code));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Delivery verification code copied to clipboard'),
                  duration: Duration(seconds: 2),
                ),
              );
            },
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: AppTheme.primary.withValues(alpha: 0.2),
                ),
                boxShadow: AppTheme.shadowSm,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    code,
                    key: const Key('merchant_delivery_verification_code_text'),
                    style: GoogleFonts.inter(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: AppTheme.primary,
                      letterSpacing: 2.5,
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Icon(
                    Icons.copy_rounded,
                    size: 14,
                    color: AppTheme.muted,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }


  // The customer placed one order across several vendors, so this page shows it as one order:
  // a single status/map/tracking view (driven by the primary record in _order) plus every
  // vendor's own items, price and status listed together underneath — not a picker the customer
  // has to tap through to see each store separately. Tapping a row opens that vendor's items in
  // a bottom sheet (_showVendorItemsSheet) instead of switching the whole screen to it.
  Widget _buildGroupOrdersList() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppTheme.primarySoft,
        borderRadius: BorderRadius.circular(AppTheme.rMd),
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.store_mall_directory_rounded,
                  size: 16, color: AppTheme.primary),
              const SizedBox(width: 6),
              Text(
                'Your order (${_groupOrders.length} stores)',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: AppTheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ..._groupOrders.map(
            (gOrder) => Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(AppTheme.rSm),
                  onTap: () => _showVendorItemsSheet(gOrder),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                gOrder.merchantName,
                                style: GoogleFonts.inter(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _shortStatusLabel(gOrder),
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  color: AppTheme.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formatNaira(gOrder.total),
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(width: 2),
                        const Icon(Icons.chevron_right_rounded,
                            size: 18, color: AppTheme.muted),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Opens a bottom sheet listing one vendor's own line items. Tapping a
  /// row in the unified group-orders list above calls this instead of
  /// switching the whole screen to that vendor, so the single-order
  /// tracking view (status/timeline/map) stays intact while the customer
  /// can still see what they ordered from every store in the group.
  void _showVendorItemsSheet(MerchantOrder gOrder) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return SheetSurface(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(sheetCtx).size.height * 0.7,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        gOrder.merchantName,
                        style: GoogleFonts.inter(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      _shortStatusLabel(gOrder),
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.muted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Divider(height: 1),
                const SizedBox(height: 10),
                if (gOrder.items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      "Item details aren't available for this store.",
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: AppTheme.muted,
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        children: gOrder.items.map(_buildItemRow).toList(),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _shortStatusLabel(MerchantOrder o) => switch (o.status) {
        MerchantOrderStatus.pending => 'Order placed',
        MerchantOrderStatus.confirmed => 'Confirmed',
        MerchantOrderStatus.preparing => 'Preparing',
        MerchantOrderStatus.readyForPickup => 'Ready for pickup',
        MerchantOrderStatus.pickedUp => 'Picked up',
        MerchantOrderStatus.delivered => 'Delivered',
        MerchantOrderStatus.cancelled => 'Cancelled',
        MerchantOrderStatus.declined => 'Declined',
      };

  /// Renders one line item (name, quantity, options, notes, price). Shared by
  /// the primary order's item list in [_buildOrderDetailsCard] and by the
  /// per-vendor bottom sheet in [_showVendorItemsSheet] so every store's
  /// items look identical wherever they're shown on this screen.
  Widget _buildItemRow(MerchantOrderItem item) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        '${item.quantity}x ${item.name}',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (!item.requiresPrep) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1.5),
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
                      ),
                    ],
                  ],
                ),
                if (item.optionsSummary.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    item.optionsSummary,
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.muted,
                    ),
                  ),
                ],
                if (item.notes != null &&
                    item.notes!.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    'Note: ${item.notes!}',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontStyle: FontStyle.italic,
                      color: AppTheme.muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Text(
            formatNaira(item.price * item.quantity),
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrderDetailsCard(MerchantOrder order) {
    final isGroup = order.groupReference != null;
    final isGroupPrimary = order.isGroupPrimary;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        border: Border.all(color: AppTheme.borderLight),
        boxShadow: AppTheme.shadowSm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Order Summary (${order.merchantName})',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: AppTheme.text,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (isGroup)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppTheme.primarySoft,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    isGroupPrimary
                        ? 'Multi-Vendor Primary'
                        : 'Multi-Vendor Sub-order',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.primary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 10),
          ...order.items.map(_buildItemRow),
          const SizedBox(height: 10),
          const Divider(height: 1),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Items Subtotal',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.muted,
                ),
              ),
              Text(
                formatNaira(order.subtotal),
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.text,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Delivery Fee',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.muted,
                      ),
                    ),
                    if (isGroup && isGroupPrimary)
                      Text(
                        'Combined fee for group order',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: AppTheme.muted,
                        ),
                      )
                    else if (isGroup && !isGroupPrimary)
                      Text(
                        'Included in primary group order',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: AppTheme.success,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
              Text(
                formatNaira(order.deliveryFee),
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: (isGroup && !isGroupPrimary)
                      ? AppTheme.success
                      : AppTheme.text,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Divider(height: 1),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Total Paid',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
              Text(
                formatNaira(order.total),
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w900,
                  fontSize: 16,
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
