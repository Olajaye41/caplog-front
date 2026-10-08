import 'package:flutter/foundation.dart';

class PassengerBadgeStore extends ChangeNotifier {
  int _pendingTrips = 0;
  int _unreadNotifications = 0;

  int get pendingTrips => _pendingTrips;
  int get unreadNotifications => _unreadNotifications;

  void setPendingTrips(int value) {
    final next = value < 0 ? 0 : value;
    if (next == _pendingTrips) return;
    _pendingTrips = next;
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

  void decrementUnreadNotifications([int by = 1]) {
    if (by <= 0) return;
    setUnreadNotifications(_unreadNotifications - by);
  }

  void clearUnreadNotifications() {
    if (_unreadNotifications == 0) return;
    _unreadNotifications = 0;
    notifyListeners();
  }
}
