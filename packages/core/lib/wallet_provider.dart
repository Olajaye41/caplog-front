import 'package:flutter/foundation.dart';
import 'api_service.dart';
import 'auth_provider.dart';
import 'extra_models.dart';

class WalletProvider extends ChangeNotifier {
  final AuthProvider auth;
  WalletProvider(this.auth);

  double balance = 0;
  List<WalletTx> txs = [];

  Future fetch() async {
    final res = await ApiService(token: auth.token).get('wallet');
    balance = (res['balance'] as num).toDouble();
    txs =
        (res['transactions'] as List).map((j) => WalletTx.fromJson(j)).toList();
    notifyListeners();
  }

  Future topup(double amount) async {
    await ApiService(token: auth.token)
        .post('wallet/topup', {'amount': amount});
    await fetch();
  }

  Future withdraw(double amount) async {
    await ApiService(token: auth.token)
        .post('wallet/withdraw', {'amount': amount});
    await fetch();
  }
}
