import 'package:flutter/foundation.dart';

class MerchantBadgeStore extends ChangeNotifier {
  int _pendingOrders = 0;
  int _unreadNotifications = 0;

  int get pendingOrders => _pendingOrders;
  int get unreadNotifications => _unreadNotifications;

  void setPendingOrders(int value) {
    final next = value < 0 ? 0 : value;
    if (next == _pendingOrders) return;
    _pendingOrders = next;
    notifyListeners();
  }

  void setUnreadNotifications(int value) {
    final next = value < 0 ? 0 : value;
    if (next == _unreadNotifications) return;
    _unreadNotifications = next;
    notifyListeners();
  }

  void incrementUnreadNotifications([int by = 1]) {
    if (by <= 0) return;
    _unreadNotifications += by;
    notifyListeners();
  }

  void clearUnreadNotifications() {
    if (_unreadNotifications == 0) return;
    _unreadNotifications = 0;
    notifyListeners();
  }
}
