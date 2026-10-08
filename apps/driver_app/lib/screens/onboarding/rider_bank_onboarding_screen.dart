import 'package:core/auth_store.dart';
import 'package:core/api_service.dart';
import 'package:core/user_message.dart';
import 'package:core/theme.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/ui_primitives.dart';

class RiderBankOnboardingScreen extends StatefulWidget {
  const RiderBankOnboardingScreen({super.key});

  @override
  State<RiderBankOnboardingScreen> createState() =>
      _RiderBankOnboardingScreenState();
}

class _RiderBankOnboardingScreenState
    extends State<RiderBankOnboardingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _bankNameCtrl = TextEditingController();
  final _accountNumberCtrl = TextEditingController();
  final _accountNameCtrl = TextEditingController();

  bool _loading = false;
  String? _error;
  List<Map<String, dynamic>> _banks = const [];
  bool _loadingBanks = false;
  String? _selectedBankCode;
  String? _selectedBankName;

  @override
  void initState() {
    super.initState();
    _loadBanks();
  }

  @override
  void dispose() {
    _bankNameCtrl.dispose();
    _accountNumberCtrl.dispose();
    _accountNameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final authStore = context.read<AuthStore>();
    final token = authStore.token;
    if (token == null) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final api = ApiService(token: token);
      await api.post('driver/onboarding/bank', {
        'bank_name': _selectedBankName ?? _bankNameCtrl.text.trim(),
        'bank_code': _selectedBankCode,
        'bank_account': _accountNumberCtrl.text.trim(),
        'account_name': _accountNameCtrl.text.trim(),
      });

      await authStore.refreshProfile(baseUrl: ApiService.baseUrl);

      if (!mounted) return;
      Navigator.of(context).pushReplacementNamed('/onboarding/safety');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = userMessage(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadBanks() async {
    final token = context.read<AuthStore>().token;
    if (token == null) return;
    setState(() {
      _loadingBanks = true;
    });
    try {
      final api = ApiService(token: token);
      final response = await api.get('banks');
      final raw = response is Map ? response['banks'] : null;
      if (raw is List) {
        final items = <Map<String, dynamic>>[];
        for (final entry in raw) {
          if (entry is Map) {
            final name = entry['name']?.toString();
            final code = entry['code']?.toString();
            if (name != null && code != null) {
              items.add({'name': name, 'code': code});
            }
          }
        }
        if (mounted) {
          setState(() {
            _banks = items;
          });
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = userMessage(e, fallback: 'Unable to load banks. Please try again.'));
    } finally {
      if (mounted) {
        setState(() => _loadingBanks = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ResponsiveScaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(
        title: const Text('Payout details'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Where should we pay you?',
                  style: theme.textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  'Add an active bank account to receive your delivery earnings.',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: AppTheme.muted),
                ),
                const SizedBox(height: 16),
                if (_error != null) ...[
                  Text(
                    _error!,
                    style: const TextStyle(color: Colors.red, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                ],
                Card(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.rLg),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      children: [
                        if (_banks.isNotEmpty)
                          DropdownButtonFormField<String>(
                            initialValue: _selectedBankCode,
                            decoration:
                                const InputDecoration(labelText: 'Bank'),
                            items: _banks
                                .map(
                                  (bank) => DropdownMenuItem<String>(
                                    value: bank['code']?.toString(),
                                    child: Text(bank['name']?.toString() ?? ''),
                                  ),
                                )
                                .toList(),
                            onChanged: (value) {
                              final match = _banks.firstWhere(
                                (bank) => bank['code'] == value,
                                orElse: () => <String, dynamic>{},
                              );
                              setState(() {
                                _selectedBankCode = value;
                                _selectedBankName =
                                    match['name']?.toString() ?? '';
                              });
                            },
                            validator: (value) =>
                                (value == null || value.trim().isEmpty)
                                    ? 'Select a bank'
                                    : null,
                          )
                        else
                          TextFormField(
                            controller: _bankNameCtrl,
                            decoration:
                                const InputDecoration(labelText: 'Bank name'),
                            validator: (v) => (v == null || v.trim().isEmpty)
                                ? 'Enter bank name'
                                : null,
                          ),
                        if (_loadingBanks) ...[
                          const SizedBox(height: 8),
                          const Align(
                            alignment: Alignment.centerLeft,
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _accountNumberCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Account number',
                          ),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Enter account number'
                              : null,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _accountNameCtrl,
                          decoration:
                              const InputDecoration(labelText: 'Account name'),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Enter account name'
                              : null,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _loading ? null : _submit,
                    child: _loading
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Save & continue'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
