import 'package:flutter/foundation.dart';
import 'api_service.dart';
import 'auth_provider.dart';

class ProfileProvider extends ChangeNotifier {
  final AuthProvider auth;
  ProfileProvider(this.auth);

  UserModel? me;

  Future load() async {
    final res = await ApiService(token: auth.token).get('me');
    me = UserModel.fromJson(res['user']);
    notifyListeners();
  }

  Future update(Map<String, dynamic> data) async {
    final res =
        await ApiService(token: auth.token).post('profile/update', data);
    me = UserModel.fromJson(res['user']);
    notifyListeners();
  }
}
