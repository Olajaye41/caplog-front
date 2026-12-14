import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math';
import 'package:core/api_client.dart';
import 'package:core/api_exception.dart';
import 'package:core/user_message.dart';
import 'package:core/auth_store.dart';
import 'package:core/config.dart';
import 'package:core/map/route_layer.dart';
import 'package:core/map/shared_map_view.dart';
import 'package:core/services/directions_service.dart';
import 'package:core/services/places_service.dart';
import 'package:core/services/polling.dart';
import 'package:core/theme.dart';
import 'package:core/utils/safe_map.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api_config.dart';
import '../utils/rider_assignment_timing.dart';
import 'package:core/ui_primitives.dart';

const _adminOrderPhoneDisplay = '0704 255 4059';
const _adminOrderPhoneDial = '07042554059';

class RideSelectionScreen extends StatefulWidget {
  final ApiClient? apiClient;
  const RideSelectionScreen({super.key, this.apiClient});

  @override
  State<RideSelectionScreen> createState() => _RideSelectionScreenState();
}

class _RideSelectionScreenState extends State<RideSelectionScreen>
    with SingleTickerProviderStateMixin {
  ApiClient _apiClient(String? token) =>
      widget.apiClient ?? ApiClient(baseUrl: apiBase, authToken: token);

  RideSelectionData? _data;
  RideOption? _selected;
  Map<String, dynamic>? _ride;
  bool _driverAccepted = false;
  String? _rideStatus;
  Map<String, dynamic>? _matchingContext;
  bool _requestingRide = false;
  String? _requestingOptionId;
  String? _requestError;
  bool _navigatedToTracking = false;
  bool _cancellingRide = false;

  // Unassigned rider timing state
  DateTime? _rideRequestedAt;
  DateTime? _lastResentAt;
  int _unassignedSeconds = 0;
  Timer? _unassignedTicker;
  bool _resendingRide = false;

  // Merchant order flow state
  Map<String, dynamic>? _merchantOrderData;
  String? _merchantOrderStatus;
  Duration _prepRemaining = Duration.zero;
  Timer? _prepCountdownTimer;
  bool _rideRequestSent = false;
  Poller<Map<String, dynamic>>? _merchantOrderPoller;

  GoogleMapController? _map;
  bool _drawingRoute = false;
  Set<Marker> _routeMarkers = const <Marker>{};
  Set<Polyline> _routePolylines = const <Polyline>{};
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;
  Poller<Map<String, dynamic>>? _ridePoller;

  static const List<double> _fallbackPickup = [3.4219, 6.4281];
  static const List<double> _fallbackDropoff = [3.4723, 6.44];

  String? _normalizedPaymentMethodId(String? id) {
    if (id == null) return null;
    final lower = id.toLowerCase();
    if (lower.contains('cash_transfer')) return 'cash_transfer';
    if (lower.contains('cash_atm')) return 'cash_atm';
    if (lower == 'cash') return 'cash';
    return id;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_data != null) return;
    final args = ModalRoute.of(context)?.settings.arguments;
    final parsed = RideSelectionData.fromRouteArgs(args);
    _data = parsed;
    _selected = parsed.options.isNotEmpty
        ? parsed.options.firstWhere(
            (o) => o.available,
            orElse: () => parsed.options.first,
          )
        : null;
    _ride = parsed.ride;
    _rideStatus = (_ride?['status'] ?? '').toString();
    _matchingContext = _mapFrom(_ride?['matching']);
    _driverAccepted = _isAcceptedStatus(_rideStatus);
    if (_rideStatus == 'completed' && _ride != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.pushReplacementNamed(
          context,
          '/ride-detail',
          arguments: {'ride': _ride},
        );
      });
      return;
    }
    if (_driverAccepted && _ride != null) {
      _navigateToLiveTracking();
    }
    _startRideWatcher();
    if (_ride != null && !_driverAccepted) {
      _startUnassignedTicker();
    }
    _resolveCoordinateAddresses();
  }

  void _startUnassignedTicker() {
    _unassignedTicker?.cancel();
    final createdAtStr = _ride?['created_at']?.toString();
    final createdAt =
        createdAtStr != null ? DateTime.tryParse(createdAtStr) : null;
    _rideRequestedAt ??= createdAt ?? DateTime.now();

    _updateUnassignedElapsed();
    _unassignedTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_ride == null || _driverAccepted) {
        _unassignedTicker?.cancel();
        return;
      }
      _updateUnassignedElapsed();
    });
  }

  void _updateUnassignedElapsed() {
    final elapsed = RiderAssignmentTiming.calculateElapsedSeconds(
      startedAt: _rideRequestedAt,
      lastResentAt: _lastResentAt,
      localElapsedSeconds: _unassignedSeconds,
    );
    if (_unassignedSeconds != elapsed) {
      setState(() {
        _unassignedSeconds = elapsed;
      });
    }
  }

  bool _looksLikeCoordinates(String text) {
    return RegExp(r'^-?\d+(\.\d+)?,\s*-?\d+(\.\d+)?$').hasMatch(text.trim());
  }

  void _resolveCoordinateAddresses() {
    final data = _data;
    if (data == null) return;
    final places = PlacesService(CoreConfig.googleMapsApiKey);

    if (_looksLikeCoordinates(data.pickupAddress) &&
        data.pickup != null &&
        data.pickup!.length >= 2) {
      places.reverseGeocode(data.pickup![0], data.pickup![1]).then((res) {
        if (!mounted || res == null) return;
        final name = res.placeName.isNotEmpty ? res.placeName : res.label;
        if (name.isNotEmpty) {
          setState(() {
            _data = _data?.copyWith(pickupAddress: name);
          });
        }
      }).catchError((_) {});
    }

    if (_looksLikeCoordinates(data.dropoffAddress) &&
        data.dropoff != null &&
        data.dropoff!.length >= 2) {
      places.reverseGeocode(data.dropoff![0], data.dropoff![1]).then((res) {
        if (!mounted || res == null) return;
        final name = res.placeName.isNotEmpty ? res.placeName : res.label;
        if (name.isNotEmpty) {
          setState(() {
            _data = _data?.copyWith(dropoffAddress: name);
          });
        }
      }).catchError((_) {});
    }
  }

  int? get _rideId {
    final directId = _readInt(_ride?['id']);
    if (directId != null) return directId;
    final dataId = _data?.rideId;
    return dataId;
  }

  void _startRideWatcher() {
    final rideId = _rideId;
    final token = context.read<AuthStore>().token;
    if (rideId == null || token == null) return;
    _ridePoller?.stop();
    final api = ApiClient(baseUrl: apiBase, authToken: token);
    final poller = Poller<Map<String, dynamic>>(
      interval: const Duration(seconds: 4),
      fn: () async {
        final response = await api.get('/rides/$rideId');
        return _mapFrom(response) ?? <String, dynamic>{};
      },
      onData: (payload) {
        final rideData = _mapFrom(payload['ride']);
        if (rideData != null) {
          _handleRideUpdate(
            rideData,
            matching: _mapFrom(payload['matching']),
          );
        }
      },
    );
    _ridePoller = poller;
    poller.start(runImmediately: true);
  }

  void _handleRideUpdate(
    Map<String, dynamic> ride, {
    Map<String, dynamic>? matching,
  }) {
    final status = ride['status']?.toString();
    if (status == 'no_drivers') {
      _ridePoller?.stop();
      final deliveryType = ride['delivery_type']?.toString();
      final message = status == 'no_drivers'
          ? (deliveryType == 'instant'
              ? 'No riders are available for instant delivery right now.'
              : 'No riders are available right now.')
          : 'Request sent to admin.';
      setState(() {
        _ride = ride;
        _rideStatus = status;
        _matchingContext = matching ?? _mapFrom(ride['matching']);
        _driverAccepted = false;
        _requestError = message;
      });
      if (status == 'no_drivers') {
        unawaited(_showNoDriverDialog(
          title: 'No riders available',
          message: message,
          primaryLabel: 'OK',
        ));
      }
      return;
    }

    if (status == 'cancelled' || status == 'canceled') {
      _ridePoller?.stop();
      _unassignedTicker?.cancel();
      _rideRequestedAt = null;
      _lastResentAt = null;
      _unassignedSeconds = 0;
      if (!mounted) return;
      setState(() {
        _ride = null;
        _rideStatus = null;
        _matchingContext = null;
        _driverAccepted = false;
        _rideRequestSent = false;
        _requestError = null;
      });
      if (!_cancellingRide) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Delivery request cancelled.')),
        );
      }
      return;
    }

    if (status == 'completed') {
      _ridePoller?.stop();
      _unassignedTicker?.cancel();
      _rideRequestedAt = null;
      _lastResentAt = null;
      _unassignedSeconds = 0;
      if (!mounted) return;
      setState(() {
        _ride = ride;
        _rideStatus = status;
        _matchingContext = matching ?? _mapFrom(ride['matching']);
        _driverAccepted = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.pushReplacementNamed(
          context,
          '/ride-detail',
          arguments: {'ride': ride},
        );
      });
      return;
    }

    final accepted = _isAcceptedStatus(status);
    setState(() {
      _ride = ride;
      _rideStatus = status;
      _matchingContext = matching ?? _mapFrom(ride['matching']);
      _driverAccepted = accepted;
    });
    if (accepted) {
      _unassignedTicker?.cancel();
      _navigateToLiveTracking();
    } else {
      _startUnassignedTicker();
    }
    if (_map != null) {
      unawaited(_drawRoute());
    }
  }

  bool _isAcceptedStatus(String? status) {
    const acceptedStates = {
      'accepted',
      'enroute_pickup',
      'arrived_pickup',
      'driver_arrived',
      'on_trip',
      'enroute_dropoff',
      'ride_in_progress',
      'awaiting_confirmation',
    };
    return status != null && acceptedStates.contains(status);
  }

  Future<void> _handleRideOptionTap(RideOption option) async {
    if (_requestingRide) return;
    // Block if a merchant order is already placed
    if (_merchantOrderData != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content:
              Text('Order already placed. Waiting for merchant to confirm.'),
        ),
      );
      return;
    }
    if (_ride != null && !_driverAccepted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Rider matching in progress. Please hold on.'),
        ),
      );
      return;
    }
    final data = _data;
    if (data == null) return;
    final auth = context.read<AuthStore>();
    if (auth.token == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please log in to request a delivery.')),
      );
      return;
    }
    setState(() {
      _selected = option;
      _requestingRide = true;
      _requestingOptionId = option.id;
      _requestError = null;
    });
    final api = ApiClient(baseUrl: apiBase, authToken: auth.token);
    RideOption? fallbackOption;
    final payload = {
      'pickup_address': data.pickupAddress,
      'dropoff_address': data.dropoffAddress,
      'pickup_lat': data.pickup?[1],
      'pickup_lng': data.pickup?[0],
      'dropoff_lat': data.dropoff?[1],
      'dropoff_lng': data.dropoff?[0],
      'distance_km': data.distanceKm,
      'package_description': data.packageDescription,
      'package_weight_kg': data.packageWeightKg,
      'recipient_name': data.recipientName,
      'recipient_phone': data.recipientPhone,
      'delivery_instructions': data.deliveryInstructions,
      'round_trip': data.roundTrip,
      'ride_option':
          option.metadata['id'] ?? option.metadata['code'] ?? option.id,
      'delivery_type': option.metadata['delivery_type'] ?? 'instant',
      if (data.paymentMethodId != null)
        'payment_method_id': _normalizedPaymentMethodId(data.paymentMethodId),
    };

    try {
      final String endpoint;
      final Map<String, dynamic> requestPayload;

      if (data.merchantOrder != null) {
        endpoint = '/merchant-orders';
        // delivery_fee is tracked separately so merchant only sees the order subtotal
        requestPayload = {
          ...data.merchantOrder!,
          'delivery_address': data.dropoffAddress,
          'delivery_lat': data.dropoff?[1],
          'delivery_lng': data.dropoff?[0],
          'payment_method_id': payload['payment_method_id'],
          'delivery_fee': option.price,
          'selected_ride_option':
              option.metadata['id'] ?? option.metadata['code'] ?? option.id,
        };
      } else {
        endpoint = '/rides/request';
        requestPayload = payload;
      }

      final res = await api.post(endpoint, requestPayload);
      if (!mounted) return;

      if (data.merchantOrder != null) {
        // Stay on this screen and poll for merchant status
        final orderData = _mapFrom(res['order']);
        if (orderData != null) {
          final orderId = _readInt(orderData['id']);
          setState(() {
            _merchantOrderData = orderData;
            _merchantOrderStatus = orderData['status']?.toString() ?? 'pending';
          });
          if (orderId != null) {
            _startMerchantOrderWatcher(orderId);
          }
        }
        return;
      }

      Map<String, dynamic>? ride;
      if (res is Map && res['ride'] is Map) {
        ride = safeMap(res['ride']);
      }
      if (ride != null) {
        final status = ride['status']?.toString();
        final responseMap = res is Map ? res : null;
        final matchingPayload =
            responseMap != null ? responseMap['matching'] : null;
        final rideMatching = _mapFrom(ride['matching']);
        setState(() {
          _ride = ride;
          _rideStatus = status;
          _matchingContext = _mapFrom(matchingPayload) ?? rideMatching;
          _driverAccepted = _isAcceptedStatus(_rideStatus);
        });
        _startRideWatcher();
        if (_driverAccepted) {
          _navigateToLiveTracking();
        } else {
          _startUnassignedTicker();
        }
      } else {
        setState(() {
          _requestError = 'Unable to create delivery request. Please try again.';
        });
      }
    } catch (err) {
      if (!mounted) return;
      fallbackOption = await _handleRideRequestError(err, option);
    } finally {
      if (mounted) {
        setState(() {
          _requestingRide = false;
          _requestingOptionId = null;
        });
      }
    }
    if (mounted && fallbackOption != null) {
      Future<void>.delayed(Duration.zero, () {
        _handleRideOptionTap(fallbackOption!);
      });
    }
  }

  Future<RideOption?> _handleRideRequestError(
    Object err,
    RideOption selectedOption,
  ) async {
    if (err is ApiException) {
      final context = _mapFrom(err.context);
      final status = context?['status']?.toString();
      if (status == 'no_drivers') {
        final deliveryType = context?['delivery_type']?.toString() ??
            selectedOption.metadata['delivery_type']?.toString();
        final alternatives = (context?['alternatives'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            const <String>[];
        if (deliveryType == 'instant' && alternatives.contains('shared')) {
          RideOption? sharedOption;
          for (final option in _data?.options ?? const <RideOption>[]) {
            final type = option.metadata['delivery_type']?.toString();
            if (type == 'shared' || option.id.contains('shared')) {
              sharedOption = option;
              break;
            }
          }
          final chooseShared = await _showNoDriverDialog(
            title: 'No riders available',
            message:
                'No riders are available for instant delivery right now. Switch to shared delivery?',
            primaryLabel: 'Choose shared',
            secondaryLabel: 'Cancel request',
          );
          if (!mounted) return null;
          if (chooseShared && sharedOption != null) {
            return sharedOption;
          }
          setState(() {
            _requestError =
                'No riders are available for instant delivery right now.';
          });
          return null;
        }
        await _showNoDriverDialog(
          title: 'No riders available',
          message: err.message,
          primaryLabel: 'OK',
        );
        if (!mounted) return null;
        setState(() {
          _requestError = err.message;
        });
        return null;
      }
    }

    if (!mounted) return null;
    setState(() {
      _requestError = userMessage(
        err,
        fallback: 'Unable to request delivery. Please try again.',
      );
    });
    return null;
  }

  // ─── Merchant Order Flow ───────────────────────────────────────────────────

  void _startMerchantOrderWatcher(int orderId) {
    _merchantOrderPoller?.stop();
    final token = context.read<AuthStore>().token;
    if (token == null) return;
    final api = ApiClient(baseUrl: apiBase, authToken: token);
    _merchantOrderPoller = Poller<Map<String, dynamic>>(
      interval: const Duration(seconds: 5),
      fn: () async {
        final response = await api.get('/merchant-orders/$orderId');
        return _mapFrom(response['order']) ?? <String, dynamic>{};
      },
      onData: _handleMerchantOrderUpdate,
    );
    _merchantOrderPoller!.start(runImmediately: true);
  }

  void _handleMerchantOrderUpdate(Map<String, dynamic> order) {
    final status = order['status']?.toString() ?? 'pending';
    final prepMinutes = _readInt(order['estimated_prep_minutes']);
    final confirmedAtStr = order['confirmed_at']?.toString();
    final confirmedAt =
        confirmedAtStr != null ? DateTime.tryParse(confirmedAtStr) : null;
    final ride = _mapFrom(order['ride']);
    final rideStatus = ride?['status']?.toString();
    setState(() {
      _merchantOrderData = order;
      _merchantOrderStatus = status;
      if (ride != null) {
        _ride = ride;
        _rideStatus = rideStatus;
        _matchingContext = _mapFrom(ride['matching']);
        _rideRequestSent = true;
        _driverAccepted = _isAcceptedStatus(rideStatus);
      }
    });
    if (ride != null) {
      _prepCountdownTimer?.cancel();
      _merchantOrderPoller?.stop();
      _startRideWatcher();
      if (_driverAccepted) {
        _navigateToLiveTracking();
      } else {
        _startUnassignedTicker();
      }
      return;
    }
    // Start countdown once we know prep time
    if (confirmedAt != null && prepMinutes != null) {
      if (prepMinutes <= 0) {
        _prepCountdownTimer?.cancel();
        if (_prepRemaining != Duration.zero) {
          setState(() => _prepRemaining = Duration.zero);
        }
      } else if (_prepCountdownTimer == null) {
        _startPrepCountdown(confirmedAt, prepMinutes);
      }
    }
  }

  void _startPrepCountdown(DateTime confirmedAt, int prepMinutes) {
    _prepCountdownTimer?.cancel();
    _prepCountdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final readyAt = confirmedAt.toUtc().add(Duration(minutes: prepMinutes));
      final rem = readyAt.difference(DateTime.now().toUtc());
      final remaining = rem.isNegative ? Duration.zero : rem;
      setState(() => _prepRemaining = remaining);
      if (remaining.inSeconds <= 0) {
        _prepCountdownTimer?.cancel();
      }
    });
  }

  // ──────────────────────────────────────────────────────────────────────────

  Future<bool> _showNoDriverDialog({
    required String title,
    required String message,
    required String primaryLabel,
    String? secondaryLabel,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message),
            const SizedBox(height: 12),
            Text(
              'Call admin at $_adminOrderPhoneDisplay to place order.',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await _dialAdminToPlaceOrder();
              if (ctx.mounted) {
                Navigator.of(ctx).pop(false);
              }
            },
            icon: const Icon(Icons.phone_in_talk_outlined),
            label: const Text('Call admin'),
          ),
          if (secondaryLabel != null)
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(secondaryLabel),
            ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(primaryLabel),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _dialAdminToPlaceOrder() async {
    final uri = Uri(scheme: 'tel', path: _adminOrderPhoneDial);
    final launched = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to open phone dialer.')),
      );
    }
  }

  Future<void> _cancelRideRequest() async {
    if (_cancellingRide) return;
    if (!_driverAccepted &&
        !RiderAssignmentTiming.canCancel(_unassignedSeconds)) {
      final rem =
          RiderAssignmentTiming.remainingUntilCancel(_unassignedSeconds);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Cancellation is available after 5 minutes of waiting (${RiderAssignmentTiming.formatDuration(rem)} remaining).',
          ),
        ),
      );
      return;
    }
    bool lateFeeApplies = false;
    final acceptedAtStr = _ride?['accepted_at']?.toString();
    if (acceptedAtStr != null && acceptedAtStr.isNotEmpty) {
      final acceptedAt = DateTime.tryParse(acceptedAtStr);
      if (acceptedAt != null &&
          DateTime.now().difference(acceptedAt).inSeconds > 120) {
        lateFeeApplies = true;
      }
    }
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel request?'),
        content: Text(
          lateFeeApplies
              ? 'This will stop looking for a rider and close your current request. A ₦500 fee applies after 2 minutes.'
              : 'This will stop looking for a rider and close your current request.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep waiting'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: AppTheme.error,
            ),
            child: const Text('Cancel request'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (confirm != true) return;

    final rideId = _rideId;
    if (rideId == null) {
      Navigator.of(context).maybePop();
      return;
    }

    setState(() {
      _cancellingRide = true;
      _requestError = null;
    });

    try {
      final token = context.read<AuthStore>().token;
      if (token == null) {
        throw Exception('Please log in to cancel this request.');
      }
      final api = _apiClient(token);
      await api.post('/rides/$rideId/cancel', {
        'ride_id': rideId,
      });
      _ridePoller?.stop();
      _unassignedTicker?.cancel();
      _rideRequestedAt = null;
      _lastResentAt = null;
      _unassignedSeconds = 0;
      if (!mounted) return;
      setState(() {
        _ride = null;
        _rideStatus = null;
        _matchingContext = null;
        _driverAccepted = false;
        _rideRequestSent = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Request cancelled.')),
      );
    } catch (err, stackTrace) {
      final rideAlreadyCleared =
          _ride == null && _rideStatus == null && !_rideRequestSent;
      if (!mounted || rideAlreadyCleared) {
        return;
      }
      developer.log(
        'Failed to cancel delivery request',
        error: err,
        stackTrace: stackTrace,
      );
      setState(() {
        _requestError = userMessage(
          err,
          fallback: 'Unable to cancel request. Please try again.',
        );
      });
    } finally {
      if (mounted) {
        setState(() => _cancellingRide = false);
      }
    }
  }

  Future<void> _resendRideRequest() async {
    if (_resendingRide) return;
    final rideId = _rideId;
    if (rideId == null) return;

    setState(() {
      _resendingRide = true;
      _requestError = null;
    });

    try {
      final token = context.read<AuthStore>().token;
      if (token == null) {
        throw Exception('Please log in to resend request.');
      }
      final api = _apiClient(token);
      try {
        final res = await api.post('/rides/$rideId/retry-match', {
          'ride_id': rideId,
        });
        final resMap = _mapFrom(res);
        if (resMap != null && resMap['ride'] != null) {
          _handleRideUpdate(
            _mapFrom(resMap['ride'])!,
            matching: _mapFrom(resMap['matching']),
          );
        }
      } catch (_) {
        final res = await api.get('/rides/$rideId');
        final resMap = _mapFrom(res);
        if (resMap != null && resMap['ride'] != null) {
          _handleRideUpdate(_mapFrom(resMap['ride'])!);
        }
      }

      _lastResentAt = DateTime.now();
      _unassignedSeconds = 0;
      _startUnassignedTicker();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Ride request resent. Searching for nearby riders...'),
          ),
        );
      }
    } catch (err) {
      if (mounted) {
        setState(() {
          _requestError = userMessage(
            err,
            fallback: 'Unable to resend ride request. Please try again.',
          );
        });
      }
    } finally {
      if (mounted) {
        setState(() => _resendingRide = false);
      }
    }
  }

  Future<void> _cancelMerchantOrder() async {
    if (_cancellingRide) return;
    final orderId = _readInt(_merchantOrderData?['id']);
    if (orderId == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel order?'),
        content: const Text('The merchant will be notified immediately.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep order')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Cancel order')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _cancellingRide = true);
    try {
      final token = context.read<AuthStore>().token;
      if (token == null) throw Exception('Please log in to cancel this order.');
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      await api.post('/merchant-orders/$orderId/cancel', {
        'reason': 'Cancelled by customer',
      });
      _merchantOrderPoller?.stop();
      if (!mounted) return;
      setState(() => _merchantOrderStatus = 'cancelled');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Order cancelled.')),
      );
      Navigator.of(context).maybePop();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              userMessage(
                error,
                fallback: 'Unable to cancel order. Please try again.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _cancellingRide = false);
    }
  }

  List<double>? _coordinatesFromRide(
    Map<String, dynamic>? ride,
    String prefix,
  ) {
    if (ride == null) return null;
    final lat = _readDouble(ride['${prefix}_lat']);
    final lng = _readDouble(ride['${prefix}_lng']);
    if (lat == null || lng == null) return null;
    return [lng, lat];
  }

  List<double>? _pickupLonLat() {
    return _coordinatesFromRide(_ride, 'pickup') ??
        _data?.pickup ??
        _fallbackPickup;
  }

  List<double>? _dropoffLonLat() {
    return _coordinatesFromRide(_ride, 'dropoff') ??
        _data?.dropoff ??
        _fallbackDropoff;
  }

  Future<void> _drawRoute() async {
    if (_map == null || _drawingRoute) return;
    final pickup = _pickupLonLat();
    final dropoff = _dropoffLonLat();
    if (pickup == null || dropoff == null) return;
    setState(() => _drawingRoute = true);
    final svc = DirectionsService(CoreConfig.googleMapsApiKey);
    try {
      final route = await svc.getRoute(
        fromLon: pickup[0],
        fromLat: pickup[1],
        toLon: dropoff[0],
        toLat: dropoff[1],
      );
      final overlay = RouteLayer.buildRoute(route.coordinates);
      if (mounted) {
        setState(() {
          _routeMarkers = overlay.markers;
          _routePolylines = overlay.polylines;
        });
      }
    } catch (_) {
      // ignore map errors to keep flow running
    } finally {
      if (mounted) {
        setState(() => _drawingRoute = false);
      }
    }
  }

  /// Derives map card labels based on whether this is a merchant-order flow.
  _MapStatusInfo _buildMapStatusInfo(RideSelectionData data) {
    final isMerchant = data.merchantOrder != null;

    if (!isMerchant) {
      final hasRide = _ride != null;
      final waitingOnDriver = hasRide && !_driverAccepted;
      return _MapStatusInfo(
        status: !hasRide ? 'Choose a delivery option' : _statusTitleForRide(),
        eta: !hasRide
            ? (_selected?.arrivalLabel ??
                '${data.distanceKm?.toStringAsFixed(1) ?? '--'} km')
            : (waitingOnDriver ? 'ETA 3-5 min' : 'ETA 2 min'),
        subtitle: !hasRide
            ? 'Tap an option to start delivery.'
            : _statusSubtitleForRide(),
        waiting: !hasRide || waitingOnDriver,
      );
    }

    // ── Merchant order flow ─────────────────────────────────────────────────
    if (_merchantOrderData == null) {
      return _MapStatusInfo(
        status: 'Select delivery type',
        eta: '${data.distanceKm?.toStringAsFixed(1) ?? '--'} km',
        subtitle: 'Choose a delivery option to place your order.',
        waiting: false,
      );
    }
    if (_ride != null && _driverAccepted) {
      return _MapStatusInfo(
        status: 'Rider en route',
        eta: 'ETA 2 min',
        subtitle: 'Your rider is on the way to the merchant.',
        waiting: false,
      );
    }
    if (_ride != null || _rideRequestSent) {
      return _MapStatusInfo(
        status: 'Finding rider',
        eta: 'ETA 3-5 min',
        subtitle: 'Matching you with a nearby rider...',
        waiting: true,
      );
    }
    // Merchant is preparing — show countdown
    final os = _merchantOrderStatus ?? 'pending';
    if (os == 'confirmed' || os == 'preparing') {
      if (_prepRemaining == Duration.zero) {
        return const _MapStatusInfo(
          status: 'Ready for pickup',
          eta: 'Ready',
          subtitle: 'Order confirmed! Ready for immediate pickup.',
          waiting: true,
        );
      }
      final mins = _prepRemaining.inMinutes;
      final secs = _prepRemaining.inSeconds % 60;
      final isLast5 = _prepRemaining.inMinutes <= 5;
      final countStr =
          '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
      return _MapStatusInfo(
        status: isLast5 ? 'Dispatching rider soon' : 'Merchant preparing',
        eta: countStr,
        subtitle: isLast5
            ? 'Looking for a rider now...'
            : 'Order confirmed! Prep time remaining.',
        waiting: true,
      );
    }
    if (os == 'ready_for_pickup') {
      return _MapStatusInfo(
        status: 'Ready for pickup',
        eta: 'Dispatching',
        subtitle: 'Order ready! Dispatching a rider.',
        waiting: true,
      );
    }
    // Default: pending / just placed
    return _MapStatusInfo(
      status: 'Order sent',
      eta: 'Waiting',
      subtitle: 'Waiting for merchant to accept your order.',
      waiting: true,
    );
  }

  Widget _buildTrackingMap(RideSelectionData data) {
    final pickup = _pickupLonLat() ?? _fallbackPickup;
    final center = LatLng(pickup[1], pickup[0]);
    final info = _buildMapStatusInfo(data);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(32),
        child: SizedBox(
          height: 260,
          child: Stack(
            children: [
              SharedMapView(
                center: center,
                zoom: 13.4,
                showUserPuck: false,
                markers: _routeMarkers,
                polylines: _routePolylines,
                onMapReady: (map) {
                  _map = map;
                  _drawRoute();
                },
              ),
              Positioned(
                top: 18,
                left: 18,
                right: 18,
                child: _MapStatusCard(
                  status: info.status,
                  eta: info.eta,
                  subtitle: info.subtitle,
                  waiting: info.waiting,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    );
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _animationController,
        curve: const Interval(0.0, 0.65, curve: Curves.easeOut),
      ),
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.05),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _animationController,
        curve: const Interval(0.0, 0.8, curve: Curves.easeOutCubic),
      ),
    );
    _animationController.forward();
  }

  @override
  void dispose() {
    _animationController.dispose();
    _unassignedTicker?.cancel();
    _ridePoller?.stop();
    _merchantOrderPoller?.stop();
    _prepCountdownTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data == null) {
      return const ResponsiveScaffold(
        fullBleed: true,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final isMerchantFlow = data.merchantOrder != null;
    final merchantOrderPlaced = _merchantOrderData != null;
    final waitingOnDriver = _ride != null && !_driverAccepted;
    // After order is placed and merchant hasn't dispatched yet, lock options
    final rideOptionsLocked = isMerchantFlow && merchantOrderPlaced;

    return ResponsiveScaffold(
      fullBleed: true,
      appBar: AppBar(
        title: Text(
            isMerchantFlow ? 'Order & Delivery' : 'Choose a delivery option'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: FadeTransition(
                opacity: _fadeAnimation,
                child: SlideTransition(
                  position: _slideAnimation,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildTrackingMap(data),

                      if (_requestError != null) ...[
                        const SizedBox(height: 12),
                        SurfaceCard(
                          color: AppTheme.errorLight,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.error_outline_rounded,
                                color: AppTheme.error,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  _requestError!,
                                  style: const TextStyle(
                                    color: AppTheme.error,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      // ── Merchant order status banner ─────────────────────────
                      if (isMerchantFlow && merchantOrderPlaced) ...[
                        _MerchantStatusBanner(
                          orderStatus: _merchantOrderStatus ?? 'pending',
                          prepRemaining: _prepRemaining,
                          rideRequestSent: _rideRequestSent,
                          rideAccepted: _driverAccepted,
                        ),
                        const SizedBox(height: 8),
                        if (_merchantOrderStatus == 'pending')
                          OutlinedButton.icon(
                            onPressed:
                                _cancellingRide ? null : _cancelMerchantOrder,
                            icon: const Icon(Icons.close),
                            label: Text(_cancellingRide
                                ? 'Cancelling...'
                                : 'Cancel order'),
                          ),
                        if (_rideRequestSent && !_driverAccepted) ...[
                          const SizedBox(height: 8),
                          _buildUnassignedRiderActions(),
                        ],
                      ],

                      // ── Normal ride status banner ────────────────────────────
                      if (_ride != null && !isMerchantFlow)
                        _WaitingBanner(
                          waiting: !_driverAccepted,
                          message: _driverAccepted
                              ? 'Rider en route. Tracking live.'
                              : _statusSubtitleForRide(),
                        ),
                      if (waitingOnDriver && !isMerchantFlow) ...[
                        const SizedBox(height: 8),
                        _buildUnassignedRiderActions(),
                      ],

                      const SizedBox(height: 12),

                      // Only show ride option selector before merchant order is placed
                      if (!rideOptionsLocked) ...[
                        Text(
                          isMerchantFlow
                              ? 'Select delivery type'
                              : 'Select delivery speed',
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.2,
                                  ),
                        ),
                        const SizedBox(height: 14),
                        ...data.options.map(
                          (option) => _RideOptionTile(
                            option: option,
                            selected: option.id == _selected?.id,
                            loading: _requestingRide &&
                                option.id == _requestingOptionId,
                            disabled: waitingOnDriver ||
                                !option.available ||
                                (_requestingRide &&
                                    option.id != _requestingOptionId),
                            onTap: () => _handleRideOptionTap(option),
                            onAdminCallTap: _dialAdminToPlaceOrder,
                          ),
                        ),
                      ] else ...[
                        // Show locked selection summary after order is placed
                        _SelectedRideSummary(option: _selected),
                      ],
                      if (!isMerchantFlow) ...[
                        const SizedBox(height: 16),
                        _ScheduleCard(
                          onTap: () {
                            Navigator.pushNamed(
                              context,
                              '/schedule',
                              arguments: {
                                'pickupAddress': data.pickupAddress,
                                'dropoffAddress': data.dropoffAddress,
                                'distance_km': data.distanceKm,
                                'response': data.rawResponse,
                              },
                            );
                          },
                        ),
                      ],
                      const SizedBox(height: 24),
                      _RouteSummary(
                        from: data.pickupAddress,
                        to: data.dropoffAddress,
                      ),
                      const SizedBox(height: 16),
                      _DeliverySummary(
                        description: data.packageDescription,
                        weightKg: data.packageWeightKg,
                        recipientName: data.recipientName,
                        recipientPhone: data.recipientPhone,
                        instructions: data.deliveryInstructions,
                        roundTrip: data.roundTrip,
                      ),
                      const SizedBox(height: 30),
                      const Text(
                        'Tap an option to start delivery. Your rider will be assigned immediately.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppTheme.muted,
                          fontSize: 13,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCancelRequestButton() {
    return _buildUnassignedRiderActions();
  }

  Widget _buildUnassignedRiderActions() {
    final canResend = RiderAssignmentTiming.canResend(_unassignedSeconds);
    final canCancel = RiderAssignmentTiming.canCancel(_unassignedSeconds);
    final resendRemaining =
        RiderAssignmentTiming.remainingUntilResend(_unassignedSeconds);
    final cancelRemaining =
        RiderAssignmentTiming.remainingUntilCancel(_unassignedSeconds);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (canResend) ...[
          ElevatedButton.icon(
            key: const Key('resend_ride_request_button'),
            onPressed: _resendingRide ? null : _resendRideRequest,
            icon: _resendingRide
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.refresh_rounded),
            label: Text(_resendingRide
                ? 'Resending request...'
                : 'Resend ride request'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primary,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.rMd),
              ),
            ),
          ),
        ] else ...[
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
            decoration: BoxDecoration(
              color: AppTheme.surfaceSubtle,
              borderRadius: BorderRadius.circular(AppTheme.rMd),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 8),
                Text(
                  'Resend request available in ${RiderAssignmentTiming.formatDuration(resendRemaining)}',
                  style: const TextStyle(fontSize: 13, color: AppTheme.muted),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 8),
        if (canCancel) ...[
          OutlinedButton.icon(
            key: const Key('cancel_ride_request_button'),
            onPressed: _cancellingRide ? null : _cancelRideRequest,
            icon: _cancellingRide
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.close, color: AppTheme.error),
            label: Text(_cancellingRide ? 'Cancelling...' : 'Cancel request'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.error,
              side: const BorderSide(color: AppTheme.error),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.rMd),
              ),
            ),
          ),
        ] else ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              'Cancel request button available in ${RiderAssignmentTiming.formatDuration(cancelRemaining)}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: AppTheme.muted),
            ),
          ),
        ],
      ],
    );
  }

  void _navigateToLiveTracking() {
    if (_navigatedToTracking) return;
    final data = _data;
    final ride = _ride;
    if (data == null || ride == null || !mounted) return;
    _navigatedToTracking = true;
    final option = _selected;
    final driver = _mapFrom(ride['driver']);
    final driverLocation = _mapFrom(ride['driver_location']);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Navigator.pushReplacementNamed(
        context,
        '/live-tracking',
        arguments: {
          if (option != null)
            'option': {
              'title': option.title,
              'etaMinutes': option.etaMinutes,
            },
          'distance_km': data.distanceKm,
          'pickupAddress': data.pickupAddress,
          'dropoffAddress': data.dropoffAddress,
          'rideId': ride['id'],
          if (data.paymentMethodId != null)
            'payment_method_id': data.paymentMethodId,
          'delivery_type':
              ride['delivery_type'] ?? option?.metadata['delivery_type'],
          if (ride['accepted_request_limit'] != null)
            'accepted_request_limit': ride['accepted_request_limit'],
          if (ride['accepted_requests_limit'] != null)
            'accepted_requests_limit': ride['accepted_requests_limit'],
          if (option?.metadata['accepted_request_limit'] != null)
            'accepted_request_limit':
                option?.metadata['accepted_request_limit'],
          'ride': ride,
          if (driver != null) 'driver': driver,
          if (driverLocation != null) 'driver_location': driverLocation,
        },
      ).whenComplete(() {
        _navigatedToTracking = false;
      });
    });
  }

  String? _matchingDriverName(Map<String, dynamic>? source) {
    if (source == null) return null;
    final directName = _readString(source['name']) ??
        _readString(source['driver_name']) ??
        _readString(source['full_name']) ??
        _readString(source['display_name']);
    if (directName != null && directName.trim().isNotEmpty) {
      return directName.trim();
    }
    final profile = _mapFrom(source['profile']);
    final profileName = _readString(profile?['full_name']) ??
        _readString(profile?['name']) ??
        _readString(profile?['display_name']);
    if (profileName != null && profileName.trim().isNotEmpty) {
      return profileName.trim();
    }
    return null;
  }

  String _statusTitleForRide() {
    if (_driverAccepted) {
      return 'Rider en route.';
    }

    final matching = _matchingContext ?? _mapFrom(_ride?['matching']);
    final state = matching?['state']?.toString() ??
        matching?['phase']?.toString() ??
        matching?['status']?.toString();
    final message = matching?['message']?.toString();
    if (message != null && message.trim().isNotEmpty) {
      return message.trim();
    }

    if (state == 'admin_sent' || state == 'request_sent_to_admin') {
      return 'Request sent to admin.';
    }
    if (state == 'busy' || state == 'matching_another') {
      final name = _matchingDriverName(matching) ?? 'Rider';
      return '$name currently busy, matching you with another rider.';
    }
    if (state == 'notified' || state == 'awaiting_response') {
      final name = _matchingDriverName(matching) ?? 'Rider';
      return '$name has been notified. Awaiting response.';
    }

    return _rideStatus == 'cancelled'
        ? 'Request sent to admin.'
        : 'Request sent. Rider matching in progress.';
  }

  String _statusSubtitleForRide() {
    if (_driverAccepted) {
      return 'Rider en route. Tracking live.';
    }

    final matching = _matchingContext ?? _mapFrom(_ride?['matching']);
    final state = matching?['state']?.toString() ??
        matching?['phase']?.toString() ??
        matching?['status']?.toString();
    final message = matching?['message']?.toString();
    if (message != null && message.trim().isNotEmpty) {
      return message.trim();
    }

    if (state == 'admin_sent' || state == 'request_sent_to_admin') {
      return 'We could not find an available rider, so the request has been sent to admin.';
    }
    if (state == 'busy' || state == 'matching_another') {
      return 'Matching you with another rider now.';
    }
    if (state == 'notified' || state == 'awaiting_response') {
      final name = _matchingDriverName(matching) ?? 'The rider';
      return '$name has been notified. Awaiting response.';
    }

    return 'Matching with nearby riders...';
  }
}

class _WaitingBanner extends StatelessWidget {
  const _WaitingBanner({required this.waiting, required this.message});

  final bool waiting;
  final String message;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      child: Row(
        children: [
          SizedBox(
            width: 32,
            height: 32,
            child: waiting
                ? const CircularProgressIndicator(strokeWidth: 3)
                : const Icon(Icons.check_circle, color: AppTheme.primary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StatusPill(
                  label: waiting ? 'Rider matching' : 'Rider en route.',
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  style: const TextStyle(color: AppTheme.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Simple value object returned by _buildMapStatusInfo.
class _MapStatusInfo {
  const _MapStatusInfo({
    required this.status,
    required this.eta,
    required this.subtitle,
    required this.waiting,
  });
  final String status;
  final String eta;
  final String subtitle;
  final bool waiting;
}

// ─── Merchant status banner shown inside ride-selection while waiting ──────

class _MerchantStatusBanner extends StatelessWidget {
  const _MerchantStatusBanner({
    required this.orderStatus,
    required this.prepRemaining,
    required this.rideRequestSent,
    required this.rideAccepted,
  });

  final String orderStatus;
  final Duration prepRemaining;
  final bool rideRequestSent;
  final bool rideAccepted;

  @override
  Widget build(BuildContext context) {
    final Color bgColor;
    final Color iconColor;
    final IconData icon;
    final String title;
    final String subtitle;

    if (rideAccepted) {
      bgColor = const Color(0xFFE8F5E9);
      iconColor = AppTheme.success;
      icon = Icons.directions_bike_rounded;
      title = 'Rider en route';
      subtitle = 'Your rider is heading to the merchant.';
    } else if (rideRequestSent) {
      bgColor = const Color(0xFFE3F2FD);
      iconColor = AppTheme.info;
      icon = Icons.radar_rounded;
      title = 'Finding rider';
      subtitle = 'Matching you with a nearby rider...';
    } else if (orderStatus == 'confirmed' || orderStatus == 'preparing') {
      if (prepRemaining == Duration.zero) {
        bgColor = const Color(0xFFE8F5E9);
        iconColor = AppTheme.success;
        icon = Icons.bolt_rounded;
        title = 'Ready for pickup';
        subtitle = 'Order confirmed! Items ready immediately.';
      } else {
        final mins = prepRemaining.inMinutes;
        final secs = prepRemaining.inSeconds % 60;
        final countStr =
            '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
        final isLast5 = prepRemaining.inMinutes <= 5;
        bgColor = isLast5 ? const Color(0xFFFFF3E0) : const Color(0xFFE8F5E9);
        iconColor = isLast5 ? AppTheme.warning : AppTheme.success;
        icon =
            isLast5 ? Icons.delivery_dining_rounded : Icons.soup_kitchen_rounded;
        title = isLast5 ? 'Dispatching rider soon' : 'Merchant is preparing';
        subtitle = isLast5
            ? 'Rider dispatch in $countStr'
            : 'Prep time remaining: $countStr';
      }
    } else if (orderStatus == 'ready_for_pickup') {
      bgColor = const Color(0xFFE3F2FD);
      iconColor = AppTheme.info;
      icon = Icons.inventory_2_outlined;
      title = 'Ready for pickup';
      subtitle = 'Order ready! Dispatching a rider now.';
    } else {
      // pending
      bgColor = const Color(0xFFFFF8E1);
      iconColor = Colors.orange;
      icon = Icons.hourglass_top_rounded;
      title = 'Order sent';
      subtitle = 'Waiting for merchant to confirm your order.';
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 400),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: iconColor.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: iconColor, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: AppTheme.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.muted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          if (!rideAccepted)
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: iconColor,
              ),
            ),
        ],
      ),
    );
  }
}

/// Shows the locked ride-type selection after a merchant order is placed.
class _SelectedRideSummary extends StatelessWidget {
  const _SelectedRideSummary({this.option});
  final RideOption? option;

  @override
  Widget build(BuildContext context) {
    if (option == null) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.primarySoft,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: AppTheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(option!.style.icon, color: AppTheme.primary, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  option!.title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: AppTheme.text,
                  ),
                ),
                Text(
                  option!.description,
                  style: const TextStyle(fontSize: 12, color: AppTheme.muted),
                ),
              ],
            ),
          ),
          Text(
            option!.priceLabel,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 16,
              color: AppTheme.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class _MapStatusCard extends StatelessWidget {
  const _MapStatusCard({
    required this.status,
    required this.eta,
    required this.subtitle,
    this.waiting = false,
  });

  final String status;
  final String eta;
  final String subtitle;
  final bool waiting;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: waiting ? const Color(0xFFF1F5F9) : AppTheme.primarySoft,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(
              waiting ? Icons.radar_rounded : Icons.local_shipping_rounded,
              color: waiting ? AppTheme.muted : AppTheme.primary,
              size: 22,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        status,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                          color: AppTheme.text,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      eta,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: AppTheme.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RouteSummary extends StatelessWidget {
  const _RouteSummary({
    required this.from,
    required this.to,
  });

  final String from;
  final String to;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      margin: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFF1F5F9)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _RoutePoint(
            label: 'Pickup',
            value: from,
            icon: Icons.my_location_rounded,
            color: AppTheme.primary,
          ),
          Padding(
            padding: const EdgeInsets.only(left: 20, top: 4, bottom: 4),
            child: Container(
              width: 1.5,
              height: 20,
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          _RoutePoint(
            label: 'Dropoff',
            value: to,
            icon: Icons.location_on_rounded,
            color: const Color(0xFFEF4444),
          ),
        ],
      ),
    );
  }
}

class _DeliverySummary extends StatelessWidget {
  const _DeliverySummary({
    this.description,
    this.weightKg,
    this.recipientName,
    this.recipientPhone,
    this.instructions,
    this.roundTrip = false,
  });

  final String? description;
  final double? weightKg;
  final String? recipientName;
  final String? recipientPhone;
  final String? instructions;
  final bool roundTrip;

  bool get _hasContent {
    return (description?.trim().isNotEmpty ?? false) ||
        weightKg != null ||
        (recipientName?.trim().isNotEmpty ?? false) ||
        (recipientPhone?.trim().isNotEmpty ?? false) ||
        (instructions?.trim().isNotEmpty ?? false) ||
        roundTrip;
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasContent) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(20),
      margin: const EdgeInsets.only(top: 16),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFF1F5F9)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.inventory_2_outlined,
                  size: 18, color: AppTheme.muted),
              const SizedBox(width: 8),
              Text(
                'Delivery Details',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppTheme.text,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (description != null)
            _DetailRow(label: 'Package', value: description!),
          if (recipientName != null)
            _DetailRow(label: 'Recipient', value: recipientName!),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoutePoint extends StatelessWidget {
  const _RoutePoint({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                  color: AppTheme.text,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RideOptionTile extends StatelessWidget {
  const _RideOptionTile({
    required this.option,
    required this.selected,
    required this.onTap,
    this.onAdminCallTap,
    this.loading = false,
    this.disabled = false,
  });

  final RideOption option;
  final bool selected;
  final bool loading;
  final bool disabled;
  final VoidCallback onTap;
  final VoidCallback? onAdminCallTap;

  @override
  Widget build(BuildContext context) {
    final style = option.style;
    final isGreyedOut = !option.available;
    return GestureDetector(
      onTap: (disabled || isGreyedOut) ? null : onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutQuart,
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.white.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: selected ? AppTheme.primary : const Color(0xFFE2E8F0),
            width: selected ? 2.5 : 1.5,
          ),
          boxShadow: [
            if (selected)
              BoxShadow(
                color: AppTheme.primary.withValues(alpha: 0.08),
                blurRadius: 24,
                offset: const Offset(0, 12),
              ),
          ],
        ),
        child: Opacity(
          opacity: isGreyedOut ? 0.5 : 1.0,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: selected
                            ? AppTheme.primarySoft
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Icon(
                        style.icon,
                        color: selected ? AppTheme.primary : AppTheme.muted,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              Text(
                                option.title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                  color: AppTheme.text,
                                  letterSpacing: -0.2,
                                ),
                              ),
                              if (option.badge != null && !isGreyedOut)
                                _Badge(label: option.badge!),
                              if (isGreyedOut)
                                const _Badge(
                                  label: 'Unavailable',
                                  background: Color(0xFFF1F5F9),
                                  foreground: AppTheme.muted,
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            isGreyedOut
                                ? 'No riders available for this option right now. Call admin to place order.'
                                : option.description,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppTheme.muted,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          if (isGreyedOut && onAdminCallTap != null) ...[
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: onAdminCallTap,
                                style: TextButton.styleFrom(
                                  foregroundColor: AppTheme.primary,
                                  padding: EdgeInsets.zero,
                                  minimumSize: const Size(0, 36),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                icon: const Icon(
                                  Icons.phone_in_talk_outlined,
                                  size: 18,
                                ),
                                label: const Text(
                                  'Call admin: $_adminOrderPhoneDisplay',
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          option.priceLabel,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 18,
                            color: AppTheme.text,
                            letterSpacing: -0.5,
                          ),
                        ),
                        Text(
                          isGreyedOut ? '--' : option.etaLabel,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppTheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (!option.available)
                          const Text(
                            'No riders nearby',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppTheme.muted,
                              fontWeight: FontWeight.w600,
                            ),
                          )
                        else if (option.pickupEtaMinutes != null)
                          Text(
                            'Rider ~${option.pickupEtaMinutes} min away',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppTheme.success,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                if (selected && !loading && !isGreyedOut) ...[
                  const SizedBox(height: 16),
                  Container(
                    height: 1,
                    color: const Color(0xFFF1F5F9),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(
                        Icons.electric_bolt_rounded,
                        size: 14,
                        color: AppTheme.primary,
                      ),
                      const SizedBox(width: 6),
                      const Text(
                        'Priority matching enabled',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.primary,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.primary,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Text(
                          'Confirm Delivery',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (loading) ...[
                  const SizedBox(height: 16),
                  const LinearProgressIndicator(
                    minHeight: 2,
                    backgroundColor: Color(0xFFF1F5F9),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    required this.label,
    this.background,
    this.foreground,
  });

  final String label;
  final Color? background;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final bg = background ?? const Color(0xFFE0F2FE);
    final fg = foreground ?? AppTheme.primaryDark;
    return Container(
      margin: const EdgeInsets.only(left: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        softWrap: false,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}

class _ScheduleCard extends StatelessWidget {
  const _ScheduleCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppTheme.rXl),
          color: Colors.white,
          border: Border.all(color: AppTheme.primarySoft, width: 1.4),
          boxShadow: const [
            BoxShadow(
              color: Color(0x100F172A),
              blurRadius: 18,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.primarySoft,
                borderRadius: BorderRadius.circular(18),
              ),
              child: const Icon(
                Icons.schedule_rounded,
                color: AppTheme.primary,
                size: 22,
              ),
            ),
            const SizedBox(width: 16),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Schedule for later',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                      color: AppTheme.text,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Pick a date and time',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppTheme.muted,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppTheme.muted,
            ),
          ],
        ),
      ),
    );
  }
}

class RideSelectionData {
  RideSelectionData({
    required this.pickupAddress,
    required this.dropoffAddress,
    required this.options,
    this.pickup,
    this.dropoff,
    this.distanceKm,
    this.rawResponse,
    this.ride,
    this.rideId,
    this.packageDescription,
    this.packageWeightKg,
    this.recipientName,
    this.recipientPhone,
    this.deliveryInstructions,
    this.roundTrip = false,
    this.paymentMethodId,
    this.merchantOrder,
  });

  final String pickupAddress;
  final String dropoffAddress;
  final List<RideOption> options;
  final List<double>? pickup;
  final List<double>? dropoff;
  final double? distanceKm;
  final Map<String, dynamic>? rawResponse;
  final Map<String, dynamic>? ride;
  final int? rideId;
  final String? packageDescription;
  final double? packageWeightKg;
  final String? recipientName;
  final String? recipientPhone;
  final String? deliveryInstructions;
  final bool roundTrip;
  final String? paymentMethodId;
  final Map<String, dynamic>? merchantOrder;

  RideSelectionData copyWith({
    String? pickupAddress,
    String? dropoffAddress,
    List<RideOption>? options,
    List<double>? pickup,
    List<double>? dropoff,
    double? distanceKm,
    Map<String, dynamic>? rawResponse,
    Map<String, dynamic>? ride,
    int? rideId,
    String? packageDescription,
    double? packageWeightKg,
    String? recipientName,
    String? recipientPhone,
    String? deliveryInstructions,
    bool? roundTrip,
    String? paymentMethodId,
    Map<String, dynamic>? merchantOrder,
  }) {
    return RideSelectionData(
      pickupAddress: pickupAddress ?? this.pickupAddress,
      dropoffAddress: dropoffAddress ?? this.dropoffAddress,
      options: options ?? this.options,
      pickup: pickup ?? this.pickup,
      dropoff: dropoff ?? this.dropoff,
      distanceKm: distanceKm ?? this.distanceKm,
      rawResponse: rawResponse ?? this.rawResponse,
      ride: ride ?? this.ride,
      rideId: rideId ?? this.rideId,
      packageDescription: packageDescription ?? this.packageDescription,
      packageWeightKg: packageWeightKg ?? this.packageWeightKg,
      recipientName: recipientName ?? this.recipientName,
      recipientPhone: recipientPhone ?? this.recipientPhone,
      deliveryInstructions: deliveryInstructions ?? this.deliveryInstructions,
      roundTrip: roundTrip ?? this.roundTrip,
      paymentMethodId: paymentMethodId ?? this.paymentMethodId,
      merchantOrder: merchantOrder ?? this.merchantOrder,
    );
  }

  static RideSelectionData fromRouteArgs(dynamic args) {
    final root = _mapFrom(args) ?? <String, dynamic>{};
    final response = _mapFrom(root['response']) ?? root;
    final ride = _mapFrom(root['ride']) ?? _mapFrom(response['ride']);

    final pickup = (_readString(root['pickupAddress']) ??
            _readString(response['pickupAddress']) ??
            _readString(ride?['pickup_address']) ??
            '')
        .trim();
    final dropoff = (_readString(root['dropoffAddress']) ??
            _readString(response['dropoffAddress']) ??
            _readString(ride?['dropoff_address']) ??
            '')
        .trim();
    final distance = _readDouble(root['distance_km']) ??
        _readDouble(response['distance_km']) ??
        _readDouble(ride?['distance_km']);
    final packageDescription = _readString(root['package_description']) ??
        _readString(response['package_description']) ??
        _readString(ride?['package_description']);
    final packageWeightKg = _readDouble(root['package_weight_kg']) ??
        _readDouble(response['package_weight_kg']) ??
        _readDouble(ride?['package_weight_kg']);
    final recipientName = _readString(root['recipient_name']) ??
        _readString(response['recipient_name']) ??
        _readString(ride?['recipient_name']);
    final recipientPhone = _readString(root['recipient_phone']) ??
        _readString(response['recipient_phone']) ??
        _readString(ride?['recipient_phone']);
    final deliveryInstructions = _readString(root['delivery_instructions']) ??
        _readString(response['delivery_instructions']) ??
        _readString(ride?['delivery_instructions']);
    final roundTrip = _readBool(root['round_trip']) ??
        _readBool(response['round_trip']) ??
        _readBool(ride?['round_trip']) ??
        false;
    final paymentMethodId = _readString(root['payment_method_id']) ??
        _readString(root['payment_method']) ??
        _readString(response['payment_method_id']) ??
        _readString(response['payment_method']) ??
        _readString(ride?['payment_method_id']) ??
        _readString(ride?['payment_method']);

    final pickupCoords = _readCoordinateList(root['pickup']) ??
        _coordsFromRideMap(ride, 'pickup');
    final dropoffCoords = _readCoordinateList(root['dropoff']) ??
        _coordsFromRideMap(ride, 'dropoff');
    final options = _extractOptions(response, ride, distance, pickupCoords);
    final rideId =
        _readInt(ride?['id'] ?? root['rideId'] ?? response['rideId']);

    return RideSelectionData(
      pickupAddress: pickup.isEmpty ? 'Pickup location' : pickup,
      dropoffAddress: dropoff.isEmpty ? 'Destination' : dropoff,
      options: options,
      pickup: pickupCoords,
      dropoff: dropoffCoords,
      distanceKm: distance,
      rawResponse: response,
      ride: ride,
      rideId: rideId,
      packageDescription: packageDescription,
      packageWeightKg: packageWeightKg,
      recipientName: recipientName,
      recipientPhone: recipientPhone,
      deliveryInstructions: deliveryInstructions,
      roundTrip: roundTrip,
      paymentMethodId: paymentMethodId,
      merchantOrder: _mapFrom(root['merchant_order']),
    );
  }
}

class RideOption {
  RideOption({
    required this.id,
    required this.title,
    required this.description,
    required this.price,
    required this.etaMinutes,
    required this.minSeats,
    required this.maxSeats,
    required this.rating,
    required this.style,
    this.badge,
    this.available = true,
    this.arrivalMinutes,
    this.pickupEtaMinutes,
    this.metadata = const {},
  });

  final String id;
  final String title;
  final String description;
  final double price;
  final int etaMinutes;
  final int minSeats;
  final int maxSeats;
  final double rating;
  final RideOptionStyle style;
  final String? badge;
  final bool available;
  final int? arrivalMinutes;
  final int? pickupEtaMinutes;
  final Map<String, dynamic> metadata;

  String get priceLabel => _formatCurrency(price);
  String get arrivalLabel => 'ETA ${arrivalMinutes ?? 3}-5 min';
  String get etaLabel => 'Est. Trip $etaMinutes min';
  String get seatsLabel =>
      minSeats == maxSeats ? '$minSeats' : '$minSeats-$maxSeats';
  String get ratingLabel => rating.toStringAsFixed(1);

  static RideOption? fromDynamic(
    dynamic value,
    double? distance, {
    int? arrivalMinutes,
  }) {
    final map = _mapFrom(value);
    if (map == null) return null;

    final rawId = _readString(map['id']) ??
        _readString(map['type']) ??
        _readString(map['slug']) ??
        _readString(map['code']) ??
        _readString(map['category']);
    final title = _readString(map['name']) ??
        _readString(map['title']) ??
        (rawId != null ? _titleCase(rawId) : null);
    if (title == null) return null;

    final key = (rawId ?? title).toLowerCase();
    final template = _templateForKey(key);
    final fallbackDistance = distance ?? template?.defaultDistance ?? 5;
    final style = RideOptionStyle.forKey(key);

    final price = _readDouble(map['price']) ??
        _readDouble(map['amount']) ??
        _readDouble(map['fare']) ??
        _readDouble(map['total']) ??
        (template != null
            ? template.estimatePrice(fallbackDistance)
            : _estimatePrice(fallbackDistance));

    final eta = _readInt(map['eta_minutes']) ??
        _readInt(map['eta']) ??
        _readInt(map['duration']) ??
        (template != null
            ? template.estimateEta(fallbackDistance)
            : _estimateEta(fallbackDistance));

    final minSeats = _readInt(map['min_seats']) ??
        _readInt(map['minCapacity']) ??
        _readInt(map['min_passengers']) ??
        template?.minSeats ??
        1;

    final maxSeats = _readInt(map['max_seats']) ??
        _readInt(map['capacity']) ??
        _readInt(map['maxPassengers']) ??
        template?.maxSeats ??
        max(minSeats, 4);

    final rating = _readDouble(map['rating']) ??
        _readDouble(map['driver_rating']) ??
        template?.rating ??
        4.7;

    final badge = _readString(map['badge']) ??
        (map['is_most_affordable'] == true ? 'Most Affordable' : null) ??
        style.defaultBadge ??
        template?.badge;

    final available = _readBool(map['available']) ??
        _readBool(map['is_available']) ??
        (_readInt(map['available_drivers']) ?? 1) > 0;

    final pickupEta = _readInt(map['pickup_eta_minutes']) ??
        arrivalMinutes ??
        _readInt(map['arrival_minutes']) ??
        _readInt(map['pickup_eta']);

    return RideOption(
      id: key.replaceAll(' ', '_'),
      title: title,
      description: _readString(map['description']) ??
          template?.description ??
          'Comfortable everyday deliveries',
      price: price,
      etaMinutes: max(2, eta),
      minSeats: minSeats,
      maxSeats: max(maxSeats, minSeats),
      rating: rating,
      style: style,
      badge: badge,
      available: available,
      arrivalMinutes: pickupEta,
      pickupEtaMinutes: _readInt(map['pickup_eta_minutes']),
      metadata: map,
    );
  }
}

class RideOptionStyle {
  const RideOptionStyle._({
    required this.gradient,
    required this.borderColor,
    required this.iconBackground,
    required this.iconColor,
    required this.shadowColor,
    required this.icon,
    this.badgeColor,
    this.badgeTextColor,
    this.defaultBadge,
  });

  final List<Color> gradient;
  final Color borderColor;
  final Color iconBackground;
  final Color iconColor;
  final Color shadowColor;
  final IconData icon;
  final Color? badgeColor;
  final Color? badgeTextColor;
  final String? defaultBadge;

  static const RideOptionStyle _standard = RideOptionStyle._(
    gradient: [AppTheme.primarySoft, AppTheme.primarySoft],
    borderColor: AppTheme.primary,
    iconBackground: AppTheme.infoLight,
    iconColor: AppTheme.primary,
    shadowColor: Color(0x1A048A33),
    icon: Icons.directions_car_filled,
  );

  static const RideOptionStyle _economy = RideOptionStyle._(
    gradient: [Color(0xFFF9FBFF), AppTheme.primarySoft],
    borderColor: Color(0xFFD1D9E6),
    iconBackground: Color(0xFFE8EDF6),
    iconColor: Color(0xFF334155),
    shadowColor: Color(0x121E293B),
    icon: Icons.time_to_leave_rounded,
  );

  static const RideOptionStyle _premium = RideOptionStyle._(
    gradient: [Color(0xFFFFF9E6), Color(0xFFFFF1C6)],
    borderColor: Color(0xFFF7C948),
    iconBackground: Color(0xFFFFF5D0),
    iconColor: Color(0xFFB7791F),
    shadowColor: Color(0x1AB7791F),
    icon: Icons.emoji_events_rounded,
  );

  static const RideOptionStyle _shared = RideOptionStyle._(
    gradient: [AppTheme.primarySoft, AppTheme.primarySoft],
    borderColor: AppTheme.secondary,
    iconBackground: AppTheme.primarySoft,
    iconColor: AppTheme.primary,
    shadowColor: Color(0x1020A0DF),
    icon: Icons.groups_rounded,
    badgeColor: AppTheme.secondarySoft,
    badgeTextColor: AppTheme.primaryDark,
    defaultBadge: 'Most Affordable',
  );

  static RideOptionStyle forKey(String key) {
    final lower = key.toLowerCase();
    if (lower.contains('shared')) return _shared;
    if (lower.contains('instant')) return _standard;
    if (lower.contains('premium') || lower.contains('lux')) return _premium;
    if (lower.contains('econom') || lower.contains('value')) return _economy;
    return _standard;
  }
}

class _OptionTemplate {
  const _OptionTemplate({
    required this.id,
    required this.title,
    required this.description,
    required this.baseFare,
    required this.perKm,
    required this.rating,
    required this.minSeats,
    required this.maxSeats,
    required this.etaBase,
    required this.etaPerKm,
    required this.deliveryType,
    this.badge,
  });

  final String id;
  final String title;
  final String description;
  final double baseFare;
  final double perKm;
  final double rating;
  final int minSeats;
  final int maxSeats;
  final int etaBase;
  final double etaPerKm;
  final String deliveryType;
  final String? badge;

  double get defaultDistance => 5;

  RideOption toOption(
    double distance, {
    int? arrivalMinutes,
    bool? available,
  }) {
    final style = RideOptionStyle.forKey(id);
    return RideOption(
      id: id,
      title: title,
      description: description,
      price: estimatePrice(distance),
      etaMinutes: estimateEta(distance),
      minSeats: minSeats,
      maxSeats: maxSeats,
      rating: rating,
      style: style,
      badge: badge ?? style.defaultBadge,
      arrivalMinutes: arrivalMinutes,
      available: available ?? true,
      metadata: {'delivery_type': deliveryType},
    );
  }

  double estimatePrice(double distance) => baseFare + perKm * distance;
  int estimateEta(double distance) =>
      max(2, (etaBase + etaPerKm * distance).round());
}

const List<_OptionTemplate> _optionTemplates = [
  _OptionTemplate(
    id: 'instant_delivery',
    title: 'Instant Delivery',
    description: 'Fastest delivery. Priority pickup.',
    baseFare: 1600,
    perKm: 100,
    rating: 5,
    minSeats: 1,
    maxSeats: 1,
    etaBase: 2,
    etaPerKm: 0.3,
    deliveryType: 'instant',
    badge: 'Recommended',
  ),
  _OptionTemplate(
    id: 'shared_delivery',
    title: 'Shared Delivery',
    description: 'Economy delivery. Shared with others.',
    baseFare: 1000,
    perKm: 80,
    rating: 4.6,
    minSeats: 1,
    maxSeats: 1,
    etaBase: 4,
    etaPerKm: 0.6,
    deliveryType: 'shared',
    badge: 'Best Value',
  ),
];

List<RideOption> _extractOptions(
  Map<String, dynamic> response,
  Map<String, dynamic>? ride,
  double? distance,
  List<double>? pickupCoords,
) {
  final candidates = <List<dynamic>>[];

  int? arrivalMinutes;
  if (pickupCoords != null) {
    final riders = _mapFrom(response['data'])?['riders'] as List? ??
        _mapFrom(response['data'])?['nearby_riders'] as List? ??
        response['nearby_riders'] as List? ??
        response['riders'] as List?;

    if (riders != null && riders.isNotEmpty) {
      double minDistance = double.infinity;
      for (final rider in riders) {
        final rMap = _mapFrom(rider);
        final rLat = _readDouble(rMap?['lat']);
        final rLng = _readDouble(rMap?['lng']);
        if (rLat != null && rLng != null) {
          final distSq =
              pow(pickupCoords[1] - rLat, 2) + pow(pickupCoords[0] - rLng, 2);
          if (distSq < minDistance) minDistance = distSq.toDouble();
        }
      }
      if (minDistance != double.infinity) {
        final distanceKm = sqrt(minDistance) * 111.0;
        arrivalMinutes = max(2, (distanceKm * 2.5 + 1).round());
      }
    }
  }

  void collect(dynamic source) {
    final map = _mapFrom(source);
    if (map == null) return;
    const keys = [
      'options',
      'ride_options',
      'rideOptions',
      'quotes',
      'estimates',
      'tiers',
      'variants',
      'data',
    ];
    for (final key in keys) {
      final value = map[key];
      if (value is List && value.isNotEmpty) {
        candidates.add(value);
      }
    }
  }

  collect(response);
  collect(ride);
  collect(response['data']);
  collect(response['payload']);

  for (final list in candidates) {
    final parsed = list
        .map((item) => RideOption.fromDynamic(
              item,
              distance,
              arrivalMinutes: arrivalMinutes,
            ))
        .whereType<RideOption>()
        .toList();
    if (parsed.isNotEmpty) {
      return parsed;
    }
  }

  final dist = distance ?? 5;
  final ridersFound = arrivalMinutes != null;

  return _optionTemplates.map((template) {
    bool isAvailable = true;
    if (template.id == 'instant_delivery') {
      isAvailable = ridersFound;
    }
    return template.toOption(
      dist,
      arrivalMinutes: arrivalMinutes,
      available: isAvailable,
    );
  }).toList();
}

_OptionTemplate? _templateForKey(String key) {
  final lower = key.toLowerCase();
  for (final template in _optionTemplates) {
    if (lower.contains(template.id)) {
      return template;
    }
  }
  return null;
}

Map<String, dynamic>? _mapFrom(dynamic raw) {
  if (raw == null) return null;
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map) {
    return raw.map((key, value) => MapEntry(key.toString(), value));
  }
  return null;
}

List<double>? _readCoordinateList(dynamic raw) {
  if (raw is List && raw.length >= 2) {
    final lon = _readDouble(raw[0]);
    final lat = _readDouble(raw[1]);
    if (lon != null && lat != null) {
      return [lon, lat];
    }
  }
  return null;
}

List<double>? _coordsFromRideMap(
  Map<String, dynamic>? ride,
  String prefix,
) {
  if (ride == null) return null;
  final lat = _readDouble(ride['${prefix}_lat']);
  final lng = _readDouble(ride['${prefix}_lng']);
  if (lat == null || lng == null) return null;
  return [lng, lat];
}

bool? _readBool(dynamic value) {
  if (value is bool) return value;
  if (value is String) {
    final normalized = value.toLowerCase();
    if (normalized == 'true' || normalized == '1') return true;
    if (normalized == 'false' || normalized == '0') return false;
  }
  if (value is num) return value != 0;
  return null;
}

String? _readString(dynamic value) {
  if (value == null) return null;
  if (value is String) return value;
  if (value is num) return value.toString();
  return null;
}

double? _readDouble(dynamic value) {
  if (value == null) return null;
  if (value is double) return value;
  if (value is int) return value.toDouble();
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

int? _readInt(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is double) return value.round();
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

double _estimatePrice(double distance) => 1600 + 100 * distance;

int _estimateEta(double distance) => max(2, (3 + 0.4 * distance).round());

String _titleCase(String value) {
  final parts = value.replaceAll(RegExp(r'[_\-]+'), ' ').split(RegExp(r'\s+'));
  return parts
      .where((part) => part.isNotEmpty)
      .map((part) => part[0].toUpperCase() + part.substring(1).toLowerCase())
      .join(' ');
}

String _formatCurrency(double amount) {
  final intValue = amount.round();
  final isNegative = intValue < 0;
  final digits = intValue.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    buffer.write(digits[i]);
    final remaining = digits.length - i - 1;
    if (remaining > 0 && remaining % 3 == 0) {
      buffer.write(',');
    }
  }
  const symbol = '\u20A6';
  final prefix = isNegative ? '-$symbol' : symbol;
  return '$prefix$buffer';
}
