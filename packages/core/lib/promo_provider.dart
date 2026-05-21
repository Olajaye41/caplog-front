import 'package:flutter/foundation.dart';
import 'api_service.dart';
import 'auth_provider.dart';
import 'extra_models.dart';

class PromoProvider extends ChangeNotifier {
  final AuthProvider auth;
  PromoProvider(this.auth);

  List<Promo> active = [];

  Future list() async {
    final res = await ApiService(token: auth.token).get('promos');
    active = (res['promos'] as List).map((j) => Promo.fromJson(j)).toList();
    notifyListeners();
  }

  Future<bool> apply(String code) async {
    final res = await ApiService(token: auth.token)
        .post('promos/apply', {'code': code});
    return (res['ok'] == true);
  }
}
