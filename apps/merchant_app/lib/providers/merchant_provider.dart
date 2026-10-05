import 'package:flutter/foundation.dart';
import 'package:core/api_client.dart';
import 'package:core/models/merchant.dart';
import '../api_config.dart';

class MerchantProvider extends ChangeNotifier {
  final String _token;
  Merchant? _profile;
  double _commissionRate = 0.0;
  bool _isLoading = false;

  MerchantProvider(this._token);

  Merchant? get profile => _profile;
  double get commissionRate => _commissionRate;
  bool get isLoading => _isLoading;
  bool get isOpen => _profile?.isOpen ?? false;

  Future<void> fetchProfile() async {
    _isLoading = true;
    notifyListeners();
    try {
      final api = ApiClient(baseUrl: apiBase, authToken: _token);
      final response = await api.get('/merchant/profile');
      _profile = Merchant.fromJson(response['merchant']);
      _commissionRate = (response['commission_rate'] as num?)?.toDouble() ?? 0.0;
    } catch (e) {
      debugPrint('Error fetching merchant profile: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> toggleOpen() async {
    if (_profile == null) return;
    final targetState = !isOpen;
    try {
      final api = ApiClient(baseUrl: apiBase, authToken: _token);
      await api.post('/merchant/status', {'is_open': targetState});
      // Update local state
      await fetchProfile();
    } catch (e) {
      debugPrint('Error toggling merchant status: $e');
    }
  }
}
