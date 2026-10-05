import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/user_message.dart';
import '../api_config.dart';

class MerchantOnboardingBankScreen extends StatefulWidget {
  const MerchantOnboardingBankScreen({super.key});

  @override
  State<MerchantOnboardingBankScreen> createState() =>
      _MerchantOnboardingBankScreenState();
}

class _MerchantOnboardingBankScreenState
    extends State<MerchantOnboardingBankScreen> {
  final _formKey = GlobalKey<FormState>();
  final _accNumCtrl = TextEditingController();
  final _accNameCtrl = TextEditingController();
  String? _selectedBankCode;
  List<dynamic> _banks = [];
  bool _loading = false;
  bool _fetchingBanks = true;

  @override
  void initState() {
    super.initState();
    _fetchBanks();
  }

  Future<void> _fetchBanks() async {
    try {
      final token = context.read<AuthStore>().token;
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      final response = await api.get('/banks');
      setState(() {
        _banks = response['banks'] ?? [];
        _fetchingBanks = false;
      });
    } catch (e) {
      debugPrint('Error fetching banks: $e');
      setState(() => _fetchingBanks = false);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _selectedBankCode == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Please select a bank')));
      return;
    }

    setState(() => _loading = true);
    try {
      final token = context.read<AuthStore>().token;
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      final response = await api.post('/merchant/onboarding/bank', {
        'bank_code': _selectedBankCode,
        'account_number': _accNumCtrl.text.trim(),
      });
      if (!mounted) return;
      final merchant = response['merchant'];
      if (merchant != null && merchant['account_name'] != null) {
        setState(() {
          _accNameCtrl.text = merchant['account_name'] ?? '';
        });
      }
      // Refresh profile to update local merchant status
      await context.read<AuthStore>().refreshProfile(baseUrl: apiBase);
      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(
          context, '/onboarding/review', (route) => false);
    } catch (e) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(userMessage(e, fallback: 'Unable to save bank details right now.'))));
    } finally {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: Column(
        children: [
          PremiumHeader(
            title: 'Bank Details',
            subtitle: 'Where should we send your earnings?',
            onBack: Navigator.canPop(context) ? () => Navigator.maybePop(context) : null,
          ),
          Expanded(
            child: _fetchingBanks
                ? const Center(child: ShimmerLoader(height: 200))
                : SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 680),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SlideUpItem(
                            index: 0,
                            child: DropdownButtonFormField<String>(
                              initialValue: _selectedBankCode,
                              items: _banks
                                  .map((b) => DropdownMenuItem<String>(
                                        value: b['code'],
                                        child: Text(b['name'],
                                            overflow: TextOverflow.ellipsis),
                                      ))
                                  .toList(),
                              onChanged: (v) =>
                                  setState(() => _selectedBankCode = v),
                              decoration: const InputDecoration(
                                  labelText: 'Select Bank',
                                  prefixIcon:
                                      Icon(Icons.account_balance_rounded)),
                              validator: (v) => v == null ? 'Required' : null,
                            ),
                          ),
                          const SizedBox(height: 16),
                          SlideUpItem(
                            index: 1,
                            child: TextFormField(
                              controller: _accNumCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                  labelText: 'Account Number',
                                  prefixIcon: Icon(Icons.numbers_rounded)),
                              validator: (v) => (v == null || v.trim().length < 10)
                                  ? 'Enter 10 digit account number'
                                  : null,
                            ),
                          ),
                          const SizedBox(height: 16),
                          SlideUpItem(
                            index: 2,
                            child: TextFormField(
                              controller: _accNameCtrl,
                              readOnly: true,
                              decoration: const InputDecoration(
                                labelText: 'Account Name',
                                hintText: 'Will be verified automatically',
                                prefixIcon: Icon(Icons.person_outline_rounded),
                                fillColor: AppTheme.surfaceSubtle,
                              ),
                            ),
                          ),
                          const SizedBox(height: 48),
                          SlideUpItem(
                            index: 3,
                            child: ElevatedButton(
                              onPressed: _loading ? null : _submit,
                              child: _loading
                                  ? const CircularProgressIndicator(
                                      color: Colors.white)
                                  : const Text('Continue'),
                            ),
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
