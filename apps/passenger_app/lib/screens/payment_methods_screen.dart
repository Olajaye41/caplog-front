import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/theme.dart';
import 'package:core/utils/error_message.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api_config.dart';
import 'package:core/ui_primitives.dart';

class PassengerPaymentMethodsScreen extends StatefulWidget {
  final ApiClient? apiClient;
  const PassengerPaymentMethodsScreen({super.key, this.apiClient});

  @override
  State<PassengerPaymentMethodsScreen> createState() =>
      _PassengerPaymentMethodsScreenState();
}

class _PassengerPaymentMethodsScreenState
    extends State<PassengerPaymentMethodsScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _methods = const [];
  String? _processingId;

  ApiClient _apiClient(String? token) =>
      widget.apiClient ?? ApiClient(baseUrl: apiBase, authToken: token);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final token = context.read<AuthStore>().token;
    if (token == null) {
      setState(() {
        _loading = false;
        _error = 'Please login to manage payment methods.';
      });
      return;
    }
    final api = _apiClient(token);
    try {
      final res = await api.get('/passenger/payments');
      if (!mounted) return;
      final methods = <Map<String, dynamic>>[];
      if (res is Map && res['methods'] is List) {
        for (final method in (res['methods'] as List)) {
          if (method is Map) {
            methods.add(method.map((k, v) => MapEntry(k.toString(), v)));
          }
        }
      }
      setState(() {
        _methods = methods;
        _loading = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = userFacingError(err);
        _loading = false;
      });
    }
  }

  Future<void> _setDefault(String id) async {
    await _performAction(
      id,
      () => _post('/passenger/payments/default', {'id': id}),
    );
  }

  Future<void> _deleteMethod(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Payment Method?'),
        content: const Text(
          'Are you sure you want to delete this payment method?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Delete',
              style: TextStyle(color: Colors.redAccent),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (!mounted) return;

    await _performAction(
      id,
      () async {
        final token = context.read<AuthStore>().token;
        final api = _apiClient(token);
        final res = await api.delete('/passenger/payments/$id');
        return res;
      },
    );
  }

  Future<void> _performAction(
    String id,
    Future<dynamic> Function() request,
  ) async {
    setState(() => _processingId = id);
    try {
      final res = await request();
      if (!mounted) return;
      if (res is Map && res['methods'] is List) {
        final updated = <Map<String, dynamic>>[];
        for (final method in (res['methods'] as List)) {
          if (method is Map) {
            updated.add(method.map((k, v) => MapEntry(k.toString(), v)));
          }
        }
        setState(() => _methods = updated);
      }
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(userFacingError(err))));
    } finally {
      if (mounted) {
        setState(() => _processingId = null);
      }
    }
  }

  Future<dynamic> _post(String path, Map<String, dynamic> payload) async {
    final token = context.read<AuthStore>().token;
    final api = _apiClient(token);
    return api.post(path, payload);
  }

  Future<void> _addPaymentMethod() async {
    final result = await showModalBottomSheet<_NewPaymentData>(
      context: context,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.rLg),
      ),
      builder: (_) => const _AddPaymentSheet(),
    );
    if (!mounted) return;
    if (result == null) return;
    setState(() => _processingId = 'add');
    try {
      final init = await _post('/passenger/payments/paystack/initiate', {
        'label': result.label,
      });
      final url = init['authorization_url']?.toString();
      final reference = init['reference']?.toString();
      if (url == null || reference == null) {
        throw Exception('Unable to start card verification.');
      }
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Confirm card verification'),
          content: const Text(
            'Complete the Paystack checkout and then tap confirm to save this card.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('I completed payment'),
            ),
          ],
        ),
      );
      if (confirmed != true) {
        throw Exception('Card verification was cancelled.');
      }
      final label = result.label.trim().isNotEmpty
          ? result.label.trim()
          : 'Card';
      final res = await _post('/passenger/payments', {
        'label': label,
        'paystack_reference': reference,
      });
      if (!mounted) return;
      if (res is Map && res['methods'] is List) {
        final updated = <Map<String, dynamic>>[];
        for (final method in (res['methods'] as List)) {
          if (method is Map) {
            updated.add(method.map((k, v) => MapEntry(k.toString(), v)));
          }
        }
        setState(() => _methods = updated);
      }
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(userFacingError(err))));
    } finally {
      if (mounted) {
        setState(() => _processingId = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      body: Column(
        children: [
          PremiumHeader(
            title: 'Payment Methods',
            subtitle: 'Manage how you pay for your deliveries securely',
            onBack: () => Navigator.pop(context),
            bottom: _methods.any((m) => m['is_default'] == true)
                ? GradientCard(
                    colors: [Colors.white.withValues(alpha: 0.15), Colors.white.withValues(alpha: 0.05)],
                    padding: const EdgeInsets.all(20),
                    child: Row(
                      children: [
                        const Icon(Icons.verified_user_rounded, color: Colors.white, size: 32),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('SECURE PAYMENTS', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w800, fontSize: 10, letterSpacing: 1.2)),
                              const SizedBox(height: 4),
                              Text(
                                '${_methods.firstWhere((m) => m['is_default'] == true)['label']} is your primary method',
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  )
                : null,
          ),
          Expanded(
            child: _loading
                ? const Center(child: ShimmerLoader(height: 120))
                : RefreshIndicator(
                    onRefresh: _load,
                    displacement: 20,
                    color: AppTheme.primary,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
                      children: [
                        if (_error != null)
                          SurfaceCard(
                            color: Colors.redAccent.withValues(alpha: 0.05),
                            margin: const EdgeInsets.only(bottom: 20),
                            child: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
                          ),
                        
                        _SectionHeader(title: 'Saved Methods'),
                        if (_methods.isEmpty)
                          Container(
                            padding: const EdgeInsets.all(32),
                            decoration: BoxDecoration(
                              color: AppTheme.surfaceSubtle,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(color: AppTheme.border),
                            ),
                            child: Column(
                              children: [
                                Icon(Icons.credit_card_off_rounded, size: 48, color: AppTheme.muted.withValues(alpha: 0.5)),
                                const SizedBox(height: 16),
                                const Text('No payment methods saved', style: TextStyle(color: AppTheme.muted, fontWeight: FontWeight.w600)),
                              ],
                            ),
                          )
                        else
                          ..._methods.map((method) => SlideUpItem(
                                index: _methods.indexOf(method),
                                child: _ModernPaymentCard(
                                  method: method,
                                  processing: _processingId != null &&
                                      _processingId ==
                                          method['id']?.toString(),
                                  onSetDefault: () => _setDefault(method['id'].toString()),
                                  onDelete: () => _deleteMethod(method['id'].toString()),
                                ),
                              )),
                        
                        const SizedBox(height: 24),
                        _AddMethodButton(
                          loading: _processingId == 'add',
                          onPressed: _processingId == 'add' ? null : _addPaymentMethod,
                        ),
                        
                        const SizedBox(height: 32),
                        Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: AppTheme.primarySoft.withValues(alpha: 0.3),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.shield_rounded, color: AppTheme.primary, size: 24),
                              const SizedBox(width: 16),
                              const Expanded(
                                child: Text(
                                  'Your payment information is encrypted and secure. We use PCI-compliant systems to keep your data safe.',
                                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 13, height: 1.4),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader({required this.title});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12, left: 4),
      child: Text(
        title.toUpperCase(),
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: AppTheme.muted, letterSpacing: 1.2),
      ),
    );
  }
}

class _ModernPaymentCard extends StatelessWidget {
  final Map<String, dynamic> method;
  final bool processing;
  final VoidCallback onSetDefault;
  final VoidCallback onDelete;

  const _ModernPaymentCard({
    required this.method,
    required this.processing,
    required this.onSetDefault,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final isDefault = method['is_default'] == true;
    final label = method['label']?.toString() ?? 'Payment Method';
    final type = method['type']?.toString();
    final icon = _iconFor(type);

    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: (isDefault ? AppTheme.primary : AppTheme.muted).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: isDefault ? AppTheme.primary : AppTheme.muted, size: 24),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                ),
                const SizedBox(height: 4),
                Text(
                  isDefault ? 'Primary' : 'Secondary',
                  style: TextStyle(
                    color: isDefault ? AppTheme.primary : AppTheme.muted,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            ),
          ),
          if (processing)
            const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
          else ...[
            if (!isDefault)
              IconButton(
                onPressed: onSetDefault,
                icon: const Icon(Icons.check_circle_outline_rounded, color: AppTheme.primary, size: 22),
                tooltip: 'Set as Default',
              ),
            IconButton(
              onPressed: onDelete,
              icon: const Icon(Icons.delete_sweep_rounded, color: Colors.redAccent, size: 22),
              tooltip: 'Delete',
            ),
          ],
        ],
      ),
    );
  }
}

class _AddMethodButton extends StatelessWidget {
  final bool loading;
  final VoidCallback? onPressed;
  const _AddMethodButton({required this.loading, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 18),
        decoration: BoxDecoration(
          border: Border.all(color: AppTheme.primary.withValues(alpha: 0.3), width: 1.5, style: BorderStyle.solid),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (loading)
              const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
            else
              const Icon(Icons.add_card_rounded, color: AppTheme.primary, size: 20),
            const SizedBox(width: 12),
            const Text(
              'Add New Method',
              style: TextStyle(fontWeight: FontWeight.w800, color: AppTheme.primary, fontSize: 15),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddPaymentSheet extends StatefulWidget {
  const _AddPaymentSheet();
  @override
  State<_AddPaymentSheet> createState() => _AddPaymentSheetState();
}

class _AddPaymentSheetState extends State<_AddPaymentSheet> {
  final _labelCtrl = TextEditingController();
  bool get _canSubmit => _labelCtrl.text.trim().isNotEmpty;
  @override
  void dispose() {
    _labelCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return SheetSurface(
      padding: EdgeInsets.fromLTRB(20, 24, 20, bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Save Payment Method', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 20, letterSpacing: -0.5)),
          const SizedBox(height: 8),
          const Text('Enter a label to help you identify this card.', style: TextStyle(color: AppTheme.muted, fontSize: 14)),
          const SizedBox(height: 24),
          TextField(
            controller: _labelCtrl,
            autofocus: true,
            decoration: InputDecoration(
              hintText: 'e.g. Work Card or Personal Visa',
              filled: true,
              fillColor: AppTheme.surfaceSubtle,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
              contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: _canSubmit
                ? () => Navigator.pop(context, _NewPaymentData(label: _labelCtrl.text.trim()))
                : null,
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 18),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            child: const Text('Connect with Paystack', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ),
        ],
      ),
    );
  }
}

class _NewPaymentData {
  final String label;
  const _NewPaymentData({required this.label});
}

IconData _iconFor(String? type) {
  switch (type?.toLowerCase()) {
    case 'card':
    case 'visa':
    case 'mastercard':
      return Icons.credit_card_rounded;
    case 'bank':
    case 'transfer':
      return Icons.account_balance_rounded;
    case 'cash':
      return Icons.payments_rounded;
    default:
      return Icons.account_balance_wallet_rounded;
  }
}
