import 'package:flutter/foundation.dart';
import 'api_service.dart';
import 'auth_provider.dart';
import 'models.dart';

class HistoryProvider extends ChangeNotifier {
  final AuthProvider auth;
  HistoryProvider(this.auth);

  List<RideModel> rides = [];

  Future fetch({String role = 'passenger'}) async {
    final res = await ApiService(token: auth.token).get('history?role=$role');
    rides = (res['rides'] as List).map((j) => RideModel.fromJson(j)).toList();
    notifyListeners();
  }
}
