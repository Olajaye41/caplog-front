import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:core/socket_service.dart';
import 'package:core/models/merchant_order.dart';

class IncomingOrderNotifier extends ChangeNotifier {
  MerchantOrder? _incomingOrder;
  String? _activeChannel;

  MerchantOrder? get incomingOrder => _incomingOrder;

  void updateForMerchant(int? merchantId, String? authToken) {
    if (merchantId == null) {
      _incomingOrder = null;
      _activeChannel = null;
      return;
    }
    final channel = 'merchant.$merchantId';
    if (_activeChannel == channel) return;
    
    _activeChannel = channel;
    SocketService.I.subscribePrivate(channel, _handleEvent);
  }

  void _handleEvent(String event, Map<String, dynamic> data) {
    if (event == 'NewOrder' || event == 'App\\Events\\NewOrder') {
      _incomingOrder = MerchantOrder.fromJson(data['order']);
      notifyListeners();
    }
  }

  void handlePush(Map<String, dynamic> data) {
    if (data['type'] == 'new_merchant_order') {
      try {
        var rawOrder = data['order'];
        if (rawOrder is String) {
          rawOrder = json.decode(rawOrder);
        }
        if (rawOrder is Map<String, dynamic>) {
          _incomingOrder = MerchantOrder.fromJson(rawOrder);
          notifyListeners();
        }
      } catch (e) {
        debugPrint('Error parsing push order: $e');
      }
    }
  }

  void dismiss() {
    _incomingOrder = null;
    notifyListeners();
  }
}
