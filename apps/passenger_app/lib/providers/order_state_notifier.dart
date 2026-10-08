import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:core/api_client.dart';
import 'package:core/models/merchant_order.dart';


// ─── Order State Notifier ────────────────────────────────────────
/// Single canonical source for active merchant orders.
/// Replaces the fragmented polling in PassengerBadgeStore, MarketplaceHubScreen,
/// and MerchantOrderTrackingScreen. All consumers read from this provider.
///
/// Polling cadence: 30s (badge / bar visibility).
/// The tracking screen opens a tighter 5s poll for its own screen via [Poller].
class OrderStateNotifier extends ChangeNotifier {
  final String Function() _tokenProvider;
  final String _baseUrl;
  final ApiClient? _apiClient;

  OrderStateNotifier({
    required String Function() tokenProvider,
    required String baseUrl,
    ApiClient? apiClient,
  })  : _tokenProvider = tokenProvider,
        _baseUrl = baseUrl,
        _apiClient = apiClient;

  List<MerchantOrder> _activeOrders = const [];
  bool _loading = false;
  Timer? _timer;

  List<MerchantOrder> get activeOrders => _activeOrders;
  int get activeCount => _activeOrders.length;
  bool get hasActive => _activeOrders.isNotEmpty;
  MerchantOrder? get mostRecent =>
      _activeOrders.isEmpty ? null : _activeOrders.first;

  int _pauseCount = 0;

  void start() {
    _timer?.cancel();
    _fetch();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _fetch());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// Pauses the periodic 30s background poll while a dedicated screen
  /// (such as MerchantOrderTrackingScreen) is actively polling its order.
  void pausePolling() {
    _pauseCount++;
    _timer?.cancel();
    _timer = null;
  }

  /// Resumes the periodic 30s background poll when dedicated tracking closes.
  void resumePolling() {
    if (_pauseCount > 0) _pauseCount--;
    if (_pauseCount == 0 && _timer == null) {
      _timer = Timer.periodic(const Duration(seconds: 30), (_) => _fetch());
    }
  }

  /// Updates or removes an active order in memory without an extra HTTP request.
  void updateOrder(MerchantOrder updated) {
    final isTerminal = updated.status == MerchantOrderStatus.delivered ||
        updated.status == MerchantOrderStatus.cancelled ||
        updated.status == MerchantOrderStatus.declined;

    final idx = _activeOrders.indexWhere((o) => o.id == updated.id);
    if (idx != -1) {
      final list = List<MerchantOrder>.from(_activeOrders);
      if (isTerminal) {
        list.removeAt(idx);
      } else {
        list[idx] = updated;
      }
      _activeOrders = list;
      notifyListeners();
    } else if (!isTerminal) {
      _activeOrders = [updated, ..._activeOrders];
      notifyListeners();
    }
  }

  Future<void> refresh() => _fetch();

  Future<void> _fetch() async {
    if (_loading) return;
    final token = _tokenProvider();
    if (token.isEmpty) {
      _activeOrders = const [];
      notifyListeners();
      return;
    }
    _loading = true;
    try {
      final api = _apiClient ?? ApiClient(baseUrl: _baseUrl, authToken: token);
      final response = await api.get('/merchant-orders?per_page=20');
      final raw = response['orders'] ?? response['data'] ?? [];
      if (raw is! List) return;

      final all = raw
          .whereType<Map>()
          .map((m) => MerchantOrder.fromJson(Map<String, dynamic>.from(m)))
          .toList();

      _activeOrders = all.where((o) {
        return o.status != MerchantOrderStatus.delivered &&
            o.status != MerchantOrderStatus.cancelled &&
            o.status != MerchantOrderStatus.declined;
      }).toList();

      notifyListeners();
    } catch (e) {
      debugPrint('[OrderStateNotifier] fetch error: \$e');
    } finally {
      _loading = false;
    }
  }
}
