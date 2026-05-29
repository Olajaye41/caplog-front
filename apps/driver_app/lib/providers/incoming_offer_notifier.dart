import 'package:flutter/foundation.dart';

class IncomingOfferNotifier extends ChangeNotifier {
  int _revision = 0;

  int get revision => _revision;

  void handlePush(Map<String, dynamic> data) {
    final type = data['type']?.toString();
    if (type != 'ride_offer' &&
        type != 'ride_cancelled' &&
        type != 'ride_accepted') {
      return;
    }
    _revision += 1;
    notifyListeners();
  }
}
