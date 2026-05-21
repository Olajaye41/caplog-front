import 'package:flutter/foundation.dart';

class IncomingOfferNotifier extends ChangeNotifier {
  Map<String, dynamic>? _incomingOffer;

  Map<String, dynamic>? get incomingOffer => _incomingOffer;

  void handlePush(Map<String, dynamic> data) {
    final type = data['type']?.toString();
    if (type == 'ride_offer') {
      _incomingOffer = data;
      notifyListeners();
    } else if (type == 'ride_cancelled' || type == 'ride_accepted') {
      // If the ride was taken by someone else or cancelled, clear the popup
      final rideId = data['ride_id']?.toString();
      if (_incomingOffer != null && _incomingOffer!['ride_id']?.toString() == rideId) {
        dismiss();
      }
    }
  }

  void dismiss() {
    if (_incomingOffer != null) {
      _incomingOffer = null;
      notifyListeners();
    }
  }
}
