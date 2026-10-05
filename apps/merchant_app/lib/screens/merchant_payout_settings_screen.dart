import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/user_message.dart';
import 'package:google_fonts/google_fonts.dart';
import '../api_config.dart';

class MerchantPayoutSettingsScreen extends StatefulWidget {
  const MerchantPayoutSettingsScreen({super.key});

  @override
  State<MerchantPayoutSettingsScreen> createState() =>
      _MerchantPayoutSettingsScreenState();
}

class _MerchantPayoutSettingsScreenState
    extends State<MerchantPayoutSettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _accountNumberCtrl = TextEditingController();
  final _accountNameCtrl = TextEditingController();

  String? _bankCode;
  String? _bankName;
  List<dynamic> _banks = [];
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _fetchData();
  }

  Future<void> _fetchData() async {
    try {
      final token = context.read<AuthStore>().token;
      final api = ApiClient(baseUrl: apiBase, authToken: token);

      final results = await Future.wait([
        api.get('/banks'),
        api.get('/merchant/profile'),
      ]);

      setState(() {
        _banks = results[0]['banks'] ?? [];
        final merchant = results[1]['merchant'];
        _accountNumberCtrl.text = merchant['bank_account'] ?? '';
        _accountNameCtrl.text = merchant['account_name'] ?? '';
        _bankName = merchant['bank_name'];

        // Try to find bank code by name if possible
        if (_bankName != null) {
          final bank = _banks.firstWhere((b) => b['name'] == _bankName,
              orElse: () => null);
          if (bank != null) _bankCode = bank['code'];
        }

        _loading = false;
      });
    } catch (e) {
      debugPrint('Error fetching payout data: $e');
      setState(() => _loading = false);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _bankCode == null) return;

    setState(() => _saving = true);
    try {
      final token = context.read<AuthStore>().token;
      final api = ApiClient(baseUrl: apiBase, authToken: token);

      final response = await api.post('/merchant/onboarding/bank', {
        'bank_code': _bankCode,
        'account_number': _accountNumberCtrl.text,
      });

      if (!mounted) return;

      final updatedMerchant = response['merchant'];
      setState(() {
        _accountNameCtrl.text = updatedMerchant['account_name'] ?? '';
      });

      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Payout settings updated')));
      Navigator.pop(context);
    } catch (e) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(userMessage(e, fallback: 'Unable to update payout settings right now.'))));
    } finally {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: Column(
        children: [
          PremiumHeader(
            title: 'Payout Settings',
            subtitle: 'Manage where you receive your earnings',
            onBack: Navigator.canPop(context) ? () => Navigator.maybePop(context) : null,
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 680),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SurfaceCard(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              children: [
                                const Icon(Icons.account_balance_rounded,
                                    color: AppTheme.primary, size: 48),
                                const SizedBox(height: 16),
                                Text(
                                  'Bank Account Details',
                                  style: GoogleFonts.inter(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 18),
                                ),
                                const SizedBox(height: 8),
                                const Text(
                                  'Earnings are automatically settled to this account.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: AppTheme.muted, fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 32),
                          DropdownButtonFormField<String>(
                            initialValue: _bankCode,
                            items: _banks
                                .map((b) => DropdownMenuItem<String>(
                                    value: b['code'], child: Text(b['name'])))
                                .toList(),
                            onChanged: (v) => setState(() => _bankCode = v),
                            decoration: const InputDecoration(
                                labelText: 'Select Bank',
                                prefixIcon: Icon(Icons.business_rounded)),
                            validator: (v) => v == null ? 'Required' : null,
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _accountNumberCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                                labelText: 'Account Number',
                                prefixIcon: Icon(Icons.numbers_rounded)),
                            validator: (v) =>
                                (v == null || v.isEmpty) ? 'Required' : null,
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _accountNameCtrl,
                            readOnly: true,
                            decoration: const InputDecoration(
                              labelText: 'Account Name',
                              hintText: 'Will be verified automatically',
                              prefixIcon: Icon(Icons.person_outline_rounded),
                              fillColor: AppTheme.surfaceSubtle,
                            ),
                          ),
                          const SizedBox(height: 40),
                          ElevatedButton(
                            onPressed: _saving ? null : _submit,
                            child: _saving
                                ? const SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                        color: Colors.white, strokeWidth: 2))
                                : const Text('Update Payout Settings'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
        ],
      ),
    );
  }
}
