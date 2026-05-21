import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api_service.dart';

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
    final sp = await SharedPreferences.getInstance();
    token = sp.getString('token');
    final u = sp.getString('user');
    if (u != null) user = UserModel.fromJson(jsonDecode(u));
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
    final sp = await SharedPreferences.getInstance();
    await sp.setString('token', token!);
    await sp.setString('user', jsonEncode(res['user']));
    notifyListeners();
    return true;
  }

  Future<void> logout() async {
    token = null;
    user = null;
    final sp = await SharedPreferences.getInstance();
    await sp.remove('token');
    await sp.remove('user');
    notifyListeners();
  }
}
