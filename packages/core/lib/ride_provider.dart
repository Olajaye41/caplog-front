import 'package:flutter/foundation.dart';
import 'api_service.dart';
import 'auth_provider.dart';
import 'models.dart';
import 'socket_service.dart';

class RideProvider extends ChangeNotifier {
  final AuthProvider auth;
  RideProvider(this.auth);
  RideModel? current;
  Map<String, dynamic>? driverLoc;

  Future<RideModel?> requestRide({
    required double plat,
    required double plng,
    required double dlat,
    required double dlng,
    String type = 'economy',
    String? promoCode,
  }) async {
    final api = ApiService(token: auth.token);
    final res = await api.post('rides/request', {
      'pickup_lat': plat,
      'pickup_lng': plng,
      'dropoff_lat': dlat,
      'dropoff_lng': dlng,
      'ride_type': type,
      if (promoCode != null && promoCode.isNotEmpty) 'promo_code': promoCode,
    });
    current = RideModel.fromJson(res['ride']);
    await _listenPassenger();
    notifyListeners();
    return current;
  }

  Future _listenPassenger() async {
    await SocketService.I.subscribePrivate('passenger.${auth.user!.id}',
        (ev, data) {
      if (ev == 'RideAssigned' && data['ride'] != null) {
        current = RideModel.fromJson(data['ride']);
        notifyListeners();
      }
      if (ev == 'DriverLocationUpdated' && data['lat'] != null) {
        driverLoc = {
          'lat': (data['lat'] as num).toDouble(),
          'lng': (data['lng'] as num).toDouble()
        };
        notifyListeners();
      }
      if (ev == 'RideStatusUpdated' && data['ride'] != null) {
        current = RideModel.fromJson(data['ride']);
        notifyListeners();
      }
    });
  }
}
