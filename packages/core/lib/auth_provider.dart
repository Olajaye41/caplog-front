import 'package:flutter/foundation.dart';
import 'api_service.dart';
import 'auth_repository.dart';

class UserModel {
  final int id;
  final String name;
  final String? phone;
  final String role;
  UserModel(
      {required this.id, required this.name, this.phone, required this.role});
  factory UserModel.fromJson(Map j) => UserModel(
      id: j['id'],
      name: j['name'] ?? '',
      phone: j['phone'],
      role: j['role'] ?? 'passenger');
}

class AuthProvider extends ChangeNotifier {
  String? token;
  UserModel? user;

  Future<void> load() async {
    await AuthRepository.instance.init();
    token = AuthRepository.instance.token;
    final storedUser = AuthRepository.instance.user;
    if (storedUser != null) user = UserModel.fromJson(storedUser);
    notifyListeners();
  }

  Future<bool> login(String identifier, String password,
      {bool usePhone = false}) async {
    final body = <String, String>{
      'password': password,
      if (usePhone) 'phone': identifier else 'email': identifier,
    };
    final res = await ApiService().post('auth/login', body);
    token = res['token'];
    user = UserModel.fromJson(res['user']);
    await AuthRepository.instance.saveAuth(token!, res['user']);
    notifyListeners();
    return true;
  }

  Future<void> logout() async {
    token = null;
    user = null;
    await AuthRepository.instance.clear();
    notifyListeners();
  }
}
