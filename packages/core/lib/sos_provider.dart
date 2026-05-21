import 'package:flutter/foundation.dart';
import 'api_service.dart';
import 'auth_provider.dart';
import 'extra_models.dart';

class SosProvider extends ChangeNotifier {
  final AuthProvider auth;
  SosProvider(this.auth);

  List<SosContact> contacts = [];

  Future list() async {
    final res = await ApiService(token: auth.token).get('sos/contacts');
    contacts =
        (res['contacts'] as List).map((j) => SosContact.fromJson(j)).toList();
    notifyListeners();
  }

  Future add(String name, String phone) async {
    await ApiService(token: auth.token)
        .post('sos/contacts', {'name': name, 'phone': phone});
    await list();
  }

  Future remove(int id) async {
    await ApiService(token: auth.token).post('sos/contacts/delete', {'id': id});
    await list();
  }

  Future trigger(double lat, double lng, {String? note}) async {
    await ApiService(token: auth.token)
        .post('sos/trigger', {'lat': lat, 'lng': lng, 'note': note});
  }
}
