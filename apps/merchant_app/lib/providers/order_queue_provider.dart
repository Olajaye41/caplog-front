import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:core/api_client.dart';
import 'package:core/models/merchant_order.dart';
import 'package:core/services/polling.dart';
import 'package:core/services/ringtone_service.dart';
import 'package:core/socket_service.dart';
import 'package:core/user_message.dart';
import '../api_config.dart';
import '../services/merchant_badge_store.dart';

class OrderQueueProvider extends ChangeNotifier {
  String _token;
  int _merchantId;
  MerchantBadgeStore? _badgeStore;
  final VoidCallback _startRinging;
  final VoidCallback _stopRinging;
  final Set<int> _mutedPendingOrderIds = <int>{};
  bool _isRinging = false;

  void updateAuth(String token, int merchantId, [MerchantBadgeStore? badgeStore]) {
    final changed = _token != token || _merchantId != merchantId;
    _token = token;
    _merchantId = merchantId;
    if (badgeStore != null) {
      _badgeStore = badgeStore;
      _badgeStore?.setPendingOrders(_pendingOrders.length);
    }
    if (changed && token.isNotEmpty && merchantId != 0) {
      debugPrint(
          '[OrderQueue] Auth updated — starting poller for merchant $merchantId');
      _poller.start(runImmediately: true);
      _subscribeToSocket();
      unawaited(fetchHistory().catchError((_) => <MerchantOrder>[]));
    }
  }

  List<MerchantOrder> _pendingOrders = [];
  List<MerchantOrder> _preparingOrders = [];
  List<MerchantOrder> _readyOrders = [];
  List<MerchantOrder> _historyOrders = [];
  final Set<int> _confirmingOrderIds = <int>{};
  final bool _isLoading = false;
  bool _isLoadingHistory = false;
  String? _lastFetchError;
  String? _historyError;
  late Poller<Map<String, List<MerchantOrder>>> _poller;

  OrderQueueProvider(
    this._token,
    this._merchantId, [
    this._badgeStore,
    VoidCallback? startRinging,
    VoidCallback? stopRinging,
  ])  : _startRinging = startRinging ?? RingtoneService.start,
        _stopRinging = stopRinging ?? RingtoneService.stop {
    _poller = Poller(
      fn: _fetchOrders,
      interval: const Duration(seconds: 15),
      onData: (data) {
        _applyOrders(
          pending: data['pending'] ?? [],
          preparing: data['preparing'] ?? [],
          ready: data['ready'] ?? [],
        );
        _lastFetchError = null;
        _badgeStore?.setPendingOrders(_pendingOrders.length);
        notifyListeners();
      },
    );
  }

  List<MerchantOrder> get pendingOrders => _pendingOrders;
  List<MerchantOrder> get preparingOrders => _preparingOrders;
  List<MerchantOrder> get readyOrders => _readyOrders;
  List<MerchantOrder> get historyOrders => _historyOrders;
  bool get isLoading => _isLoading;
  bool get isLoadingHistory => _isLoadingHistory;
  bool get isRinging => _isRinging;
  String? get historyError => _historyError;
  bool isConfirming(int orderId) => _confirmingOrderIds.contains(orderId);

  void _updateRingingState() {
    final paidPendingIds = _pendingOrders.where((o) => o.isPaid).map((o) => o.id).toSet();
    if (paidPendingIds.isEmpty) {
      if (_isRinging) {
        _isRinging = false;
        _stopRinging();
      }
      _mutedPendingOrderIds.clear();
    } else {
      final hasUnmuted = paidPendingIds.any((id) => !_mutedPendingOrderIds.contains(id));
      if (hasUnmuted) {
        if (!_isRinging) {
          _isRinging = true;
          _startRinging();
        }
      } else {
        if (_isRinging) {
          _isRinging = false;
          _stopRinging();
        }
      }
    }
  }

  void _applyOrders({
    required List<MerchantOrder> pending,
    required List<MerchantOrder> preparing,
    required List<MerchantOrder> ready,
  }) {
    _pendingOrders = pending;
    _preparingOrders = preparing;
    _readyOrders = ready;
    _updateRingingState();
  }

  void mute() {
    _mutedPendingOrderIds.addAll(_pendingOrders.where((o) => o.isPaid).map((o) => o.id));
    if (_isRinging) {
      _isRinging = false;
      _stopRinging();
      notifyListeners();
    }
  }

  @visibleForTesting
  void setOrdersForTesting({
    List<MerchantOrder>? pending,
    List<MerchantOrder>? preparing,
    List<MerchantOrder>? ready,
    List<MerchantOrder>? history,
  }) {
    _applyOrders(
      pending: pending ?? _pendingOrders,
      preparing: preparing ?? _preparingOrders,
      ready: ready ?? _readyOrders,
    );
    if (history != null) {
      _historyOrders = history;
    }
    notifyListeners();
  }

  void init() {
    if (_token.isEmpty || _merchantId == 0) {
      debugPrint('[OrderQueue] Skipping init — no token/merchantId yet');
      return;
    }
    _poller.start(runImmediately: true);
    _subscribeToSocket();
    unawaited(fetchHistory().catchError((_) => <MerchantOrder>[]));
  }

  @override
  void dispose() {
    if (_isRinging) {
      _isRinging = false;
      _stopRinging();
    }
    _poller.stop();
    _unsubscribeFromSocket();
    super.dispose();
  }

  Future<Map<String, List<MerchantOrder>>> _fetchOrders() async {
    if (_token.isEmpty || _merchantId == 0) {
      debugPrint('[OrderQueue] Skipping fetch — no token/merchantId');
      return {'pending': [], 'preparing': []};
    }
    try {
      final api = ApiClient(baseUrl: apiBase, authToken: _token);
      final response = await api.get('/merchant/orders');
      debugPrint('[OrderQueue] Raw response: $response');
      final allOrders = (response['orders'] as List? ?? [])
          .map((j) {
            try {
              return MerchantOrder.fromJson(Map<String, dynamic>.from(j));
            } catch (e) {
              debugPrint('[OrderQueue] Failed to parse order: $j — $e');
              return null;
            }
          })
          .whereType<MerchantOrder>()
          .toList();

      debugPrint(
          '[OrderQueue] Fetched ${allOrders.length} orders (pending: ${allOrders.where((o) => o.status == MerchantOrderStatus.pending).length})');

      return {
        'pending': allOrders
            .where((o) => o.status == MerchantOrderStatus.pending)
            .toList(),
        'preparing': allOrders
            .where((o) =>
                o.status == MerchantOrderStatus.confirmed ||
                o.status == MerchantOrderStatus.preparing)
            .toList(),
        'ready': allOrders
            .where((o) => o.status == MerchantOrderStatus.readyForPickup)
            .toList(),
      };
    } catch (e, st) {
      _lastFetchError = userMessage(e, fallback: 'Unable to fetch orders right now.');
      debugPrint('[OrderQueue] Fetch error: $e\n$st');
      return {'pending': [], 'preparing': [], 'ready': []};
    }
  }

  String? get lastFetchError => _lastFetchError;

  void refresh() {
    if (_token.isEmpty || _merchantId == 0) return;
    _poller.start(runImmediately: true);
    unawaited(fetchHistory().catchError((_) => <MerchantOrder>[]));
  }

  Future<void> _subscribeToSocket() async {
    await SocketService.I.subscribePrivate('merchant.$_merchantId',
        (event, data) {
      if (event == 'NewOrder' || event == 'OrderUpdated') {
        refresh();
      }
    });
  }

  Future<void> _unsubscribeFromSocket() async {
    await SocketService.I.unsubscribePrivate('merchant.$_merchantId');
  }

  Future<void> confirmOrder(int orderId, int prepMinutes) async {
    if (_confirmingOrderIds.contains(orderId)) return;
    _confirmingOrderIds.add(orderId);
    notifyListeners();
    try {
      final api = ApiClient(baseUrl: apiBase, authToken: _token);
      await api.post('/merchant/orders/$orderId/confirm', {
        'prep_minutes': prepMinutes,
      });
      refresh();
    } catch (e) {
      debugPrint('Error confirming order: $e');
      rethrow;
    } finally {
      _confirmingOrderIds.remove(orderId);
      notifyListeners();
    }
  }

  Future<void> acceptOrder(int orderId) async {
    try {
      final api = ApiClient(baseUrl: apiBase, authToken: _token);
      await api.post('/merchant/orders/$orderId/accept', {});
      refresh();
    } catch (e) {
      debugPrint('Error accepting order: $e');
      rethrow;
    }
  }

  Future<void> declineOrder(int orderId) async {
    try {
      final api = ApiClient(baseUrl: apiBase, authToken: _token);
      await api.post('/merchant/orders/$orderId/decline', {});
      _pendingOrders =
          _pendingOrders.where((order) => order.id != orderId).toList();
      _updateRingingState();
      notifyListeners();
      refresh();
    } catch (e) {
      debugPrint('Error declining order: $e');
      rethrow;
    }
  }

  Future<List<MerchantOrder>> fetchHistory() async {
    if (_token.isEmpty || _merchantId == 0) {
      debugPrint('[OrderQueue] Skipping fetchHistory — no token/merchantId');
      _historyOrders = [];
      _isLoadingHistory = false;
      notifyListeners();
      return [];
    }
    _isLoadingHistory = true;
    _historyError = null;
    notifyListeners();
    try {
      final api = ApiClient(baseUrl: apiBase, authToken: _token);
      final response = await api.get('/merchant/orders/history');
      final orders = (response['orders'] as List? ?? [])
          .map((j) {
            try {
              return MerchantOrder.fromJson(Map<String, dynamic>.from(j));
            } catch (e) {
              debugPrint('[OrderQueue] Failed to parse history order: $j — $e');
              return null;
            }
          })
          .whereType<MerchantOrder>()
          .toList();
      _historyOrders = orders;
      return orders;
    } catch (e) {
      _historyError = userMessage(e, fallback: 'Unable to fetch order history right now.');
      rethrow;
    } finally {
      _isLoadingHistory = false;
      notifyListeners();
    }
  }

  Future<void> markReady(int orderId) async {
    try {
      final api = ApiClient(baseUrl: apiBase, authToken: _token);
      await api.post('/merchant/orders/$orderId/ready', {});
      refresh();
    } catch (e) {
      debugPrint('Error marking order ready: $e');
      rethrow;
    }
  }

  Future<void> reviewPrescription(int orderId, String status, {String? notes}) async {
    try {
      final api = ApiClient(baseUrl: apiBase, authToken: _token);
      await api.post('/merchant/orders/$orderId/prescription-review', {
        'status': status,
        if (notes != null && notes.isNotEmpty) 'notes': notes,
      });
      refresh();
    } catch (e) {
      debugPrint('Error reviewing prescription: $e');
      rethrow;
    }
  }
}
