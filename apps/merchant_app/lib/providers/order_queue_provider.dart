import 'package:flutter/foundation.dart';
import 'package:core/api_client.dart';
import 'package:core/models/merchant_order.dart';
import 'package:core/services/polling.dart';
import 'package:core/socket_service.dart';
import '../api_config.dart';

class OrderQueueProvider extends ChangeNotifier {
  String _token;
  int _merchantId;

  void updateAuth(String token, int merchantId) {
    final changed = _token != token || _merchantId != merchantId;
    _token = token;
    _merchantId = merchantId;
    if (changed && token.isNotEmpty && merchantId != 0) {
      debugPrint('[OrderQueue] Auth updated — starting poller for merchant $merchantId');
      _poller.start(runImmediately: true);
      _subscribeToSocket();
    }
  }

  List<MerchantOrder> _pendingOrders = [];
  List<MerchantOrder> _preparingOrders = [];
  bool _isLoading = false;
  late Poller<Map<String, List<MerchantOrder>>> _poller;

  OrderQueueProvider(this._token, this._merchantId) {
    _poller = Poller(
      fn: _fetchOrders,
      interval: const Duration(seconds: 15),
      onData: (data) {
        _pendingOrders = data['pending'] ?? [];
        _preparingOrders = data['preparing'] ?? [];
        notifyListeners();
      },
    );
  }

  List<MerchantOrder> get pendingOrders => _pendingOrders;
  List<MerchantOrder> get preparingOrders => _preparingOrders;
  bool get isLoading => _isLoading;

  void init() {
    if (_token.isEmpty || _merchantId == 0) {
      debugPrint('[OrderQueue] Skipping init — no token/merchantId yet');
      return;
    }
    _poller.start(runImmediately: true);
    _subscribeToSocket();
  }

  @override
  void dispose() {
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

      debugPrint('[OrderQueue] Fetched ${allOrders.length} orders (pending: ${allOrders.where((o) => o.status == MerchantOrderStatus.pending).length})');

      return {
        'pending': allOrders.where((o) => o.status == MerchantOrderStatus.pending).toList(),
        'preparing': allOrders.where((o) =>
          o.status == MerchantOrderStatus.confirmed ||
          o.status == MerchantOrderStatus.preparing
        ).toList(),
      };
    } catch (e, st) {
      debugPrint('[OrderQueue] Fetch error: $e\n$st');
      return {'pending': [], 'preparing': []};
    }
  }

  void refresh() {
    if (_token.isEmpty || _merchantId == 0) return;
    _poller.start(runImmediately: true);
  }

  Future<void> _subscribeToSocket() async {
    await SocketService.I.subscribePrivate('merchant.$_merchantId', (event, data) {
      if (event == 'NewOrder' || event == 'OrderUpdated') {
        refresh();
      }
    });
  }

  Future<void> _unsubscribeFromSocket() async {
    await SocketService.I.unsubscribePrivate('merchant.$_merchantId');
  }

  Future<void> confirmOrder(int orderId, int prepMinutes) async {
    try {
      final api = ApiClient(baseUrl: apiBase, authToken: _token);
      await api.post('/merchant/orders/$orderId/confirm', {
        'prep_minutes': prepMinutes,
      });
      refresh();
    } catch (e) {
      debugPrint('Error confirming order: $e');
      rethrow;
    }
  }

  Future<void> declineOrder(int orderId) async {
    try {
      final api = ApiClient(baseUrl: apiBase, authToken: _token);
      await api.post('/merchant/orders/$orderId/decline', {});
      _pendingOrders = _pendingOrders.where((order) => order.id != orderId).toList();
      notifyListeners();
      refresh();
    } catch (e) {
      debugPrint('Error declining order: $e');
      rethrow;
    }
  }

  Future<List<MerchantOrder>> fetchHistory() async {
    final api = ApiClient(baseUrl: apiBase, authToken: _token);
    final response = await api.get('/merchant/orders/history');
    return (response['orders'] as List? ?? [])
        .map((j) => MerchantOrder.fromJson(Map<String, dynamic>.from(j)))
        .toList();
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
}
