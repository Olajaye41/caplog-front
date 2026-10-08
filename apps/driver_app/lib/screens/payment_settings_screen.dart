import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/user_message.dart';
import 'package:core/theme.dart';
import 'package:core/utils/safe_map.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../api_config.dart';
import 'package:core/ui_primitives.dart';

class RiderPaymentSettingsScreen extends StatefulWidget {
  final ApiClient? apiClient;
  const RiderPaymentSettingsScreen({super.key, this.apiClient});

  @override
  State<RiderPaymentSettingsScreen> createState() =>
      _RiderPaymentSettingsScreenState();
}

class _RiderPaymentSettingsScreenState
    extends State<RiderPaymentSettingsScreen> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _wallet;
  Map<String, dynamic>? _bank;
  double _minWithdrawal = 5000;
  List<Map<String, dynamic>> _withdrawals = const [];
  List<String> _paymentInfo = const [];
  double _weekTotal = 0;
  int _weekTrips = 0;
  bool _withdrawing = false;
  double _pendingWithdrawals = 0;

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
    final auth = context.read<AuthStore>();
    final token = auth.token;
    if (token == null) {
      setState(() {
        _loading = false;
        _error = 'Please login to view payment settings.';
      });
      return;
    }
    final api = widget.apiClient ?? ApiClient(baseUrl: apiBase, authToken: token);
    try {
      final walletRes = await api.get('/wallet');
      final earningsRes = await api.get('/driver/earnings');
      final tripsRes = await api.get('/driver/trips');

      final wallet = safeMap(walletRes['wallet']);
      final rawBank = walletRes['bank'];
      final bank = rawBank is Map &&
              (rawBank['account']?.toString().trim().isNotEmpty ?? false)
          ? safeMap(rawBank)
          : null;
      final minWithdrawal =
          (walletRes['min_withdrawal'] as num?)?.toDouble() ?? 5000;
      final paymentInfo = walletRes['payment_info'] is List
          ? (walletRes['payment_info'] as List)
              .whereType<String>()
              .toList(growable: false)
          : [
              'Withdrawals are processed within 1-2 business days',
              'Minimum withdrawal amount is NGN ${NumberFormat.decimalPattern().format(minWithdrawal)}',
              'No withdrawal fees for bank transfers',
              'Earnings are updated in real-time after each delivery',
            ];

      final transactions = wallet['transactions'] is List
          ? (wallet['transactions'] as List)
              .whereType<Map>()
              .map((t) => t.map((k, v) => MapEntry(k.toString(), v)))
              .toList()
          : <Map<String, dynamic>>[];
      final withdrawals =
          transactions.where((t) => (t['type'] ?? '') == 'debit').toList();

      final rides = tripsRes is Map && tripsRes['rides'] is List
          ? (tripsRes['rides'] as List)
              .whereType<Map>()
              .map((t) => t.map((k, v) => MapEntry(k.toString(), v)))
              .toList()
          : <Map<String, dynamic>>[];
      final weekTrips = _countRecentTrips(rides);

      setState(() {
        _wallet = wallet;
        _bank = bank;
        _minWithdrawal = minWithdrawal;
        _paymentInfo = paymentInfo;
        _withdrawals = withdrawals;
        _pendingWithdrawals =
            (walletRes['pending_withdrawals'] as num?)?.toDouble() ?? 0;
        _weekTotal = (earningsRes['week_total'] as num?)?.toDouble() ?? 0;
        _weekTrips = weekTrips;
        _loading = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = userMessage(err, fallback: 'Unable to load payment settings right now.');
        _loading = false;
      });
    }
  }

  int _countRecentTrips(List<Map<String, dynamic>> rides) {
    final now = DateTime.now();
    final weekAgo = now.subtract(const Duration(days: 7));
    int count = 0;
    for (final ride in rides) {
      final status = (ride['status'] ?? '').toString().toLowerCase();
      if (status != 'completed') continue;
      final completed = ride['completed_at']?.toString();
      final timestamp = DateTime.tryParse(completed ?? '') ??
          DateTime.tryParse(ride['created_at']?.toString() ?? '');
      if (timestamp != null && !timestamp.isBefore(weekAgo)) {
        count += 1;
      }
    }
    return count;
  }

  Future<void> _showWithdrawDialog() async {
    final balance = (_wallet?['balance'] as num?)?.toDouble() ?? 0;
    final controller = TextEditingController();
    String? errorText;

    final amount = await showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final bottom = MediaQuery.of(context).viewInsets.bottom;
            return SheetSurface(
              padding: EdgeInsets.fromLTRB(20, 8, 20, bottom + 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Withdraw Funds',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: controller,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Amount (NGN)',
                      errorText: errorText,
                      helperText:
                          'Minimum: NGN ${NumberFormat.decimalPattern().format(_minWithdrawal)}',
                    ),
                    onChanged: (_) {
                      if (errorText != null) {
                        setSheetState(() => errorText = null);
                      }
                    },
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () {
                      final value = double.tryParse(controller.text.trim());
                      if (value == null || value <= 0) {
                        setSheetState(
                            () => errorText = 'Please enter a valid amount');
                        return;
                      }
                      if (value < _minWithdrawal) {
                        setSheetState(() => errorText =
                            'Minimum withdrawal is NGN ${NumberFormat.decimalPattern().format(_minWithdrawal)}');
                        return;
                      }
                      if (value > balance) {
                        setSheetState(() => errorText =
                            'Your available balance is lower than this amount.');
                        return;
                      }
                      Navigator.pop(context, value);
                    },
                    child: const Text('Submit'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    if (amount != null) {
      await _withdraw(amount);
    }
  }

  Future<void> _withdraw(double amount) async {
    if (_withdrawing) return;
    if (amount < _minWithdrawal) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Minimum withdrawal is NGN ${NumberFormat.decimalPattern().format(_minWithdrawal)}'),
        ),
      );
      return;
    }
    final balance = (_wallet?['balance'] as num?)?.toDouble() ?? 0;
    if (amount > balance) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Your available balance is lower than this amount.'),
        ),
      );
      return;
    }
    setState(() => _withdrawing = true);
    final api = widget.apiClient ??
        ApiClient(
          baseUrl: apiBase,
          authToken: context.read<AuthStore>().token,
        );
    try {
      final res = await api.post('/wallet/withdraw', {'amount': amount});
      if (!mounted) return;
      if (res is Map && res['error'] != null) {
        throw Exception(res['error']);
      }
      if (res is Map && res['message'] != null && res['ok'] != true) {
        throw Exception(res['message']);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Withdrawal submitted')),
      );
      await _load();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            userMessage(
              err,
              fallback: 'Unable to withdraw. Please try again.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _withdrawing = false);
      }
    }
  }

  Future<void> _changeBankAccount() async {
    final bank = _bank ?? {};
    final nameCtrl = TextEditingController(text: bank['name']?.toString());
    final accountCtrl =
        TextEditingController(text: bank['account']?.toString());
    final accountNameCtrl =
        TextEditingController(text: bank['account_name']?.toString());

    final result = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        final bottom = MediaQuery.of(context).viewInsets.bottom;
        return SheetSurface(
          padding: EdgeInsets.fromLTRB(20, 8, 20, bottom + 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Update Bank Account',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Bank Name'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: accountNameCtrl,
                decoration: const InputDecoration(labelText: 'Account Name'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: accountCtrl,
                decoration: const InputDecoration(labelText: 'Account Number'),
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () {
                  if (nameCtrl.text.trim().isEmpty ||
                      accountCtrl.text.trim().isEmpty ||
                      accountNameCtrl.text.trim().isEmpty) {
                    Navigator.pop(context);
                  } else {
                    Navigator.pop(context, {
                      'bank_name': nameCtrl.text.trim(),
                      'bank_account': accountCtrl.text.trim(),
                      'account_name': accountNameCtrl.text.trim(),
                    });
                  }
                },
                child: const Text('Save'),
              ),
            ],
          ),
        );
      },
    );

    if (result != null) {
      await _submitBankDetails(result);
    }
  }

  Future<void> _submitBankDetails(Map<String, String> values) async {
    final auth = context.read<AuthStore>();
    final token = auth.token;
    if (token == null) return;
    final user = auth.user ?? {};
    final profile = safeMap(user['profile']);
    final fullName = (user['name'] ?? '').toString().trim();
    final parts = fullName.split(' ');
    final first = parts.isNotEmpty ? parts.first : 'Rider';
    final last = parts.length > 1 ? parts.sublist(1).join(' ') : first;
    final email = (user['email'] ?? 'rider@example.com').toString();

    final payload = {
      'first_name': first,
      'last_name': last,
      'email': email,
      'phone': profile['phone']?.toString(),
      'home_address': profile['home_address']?.toString(),
      'bank_name': values['bank_name'],
      'bank_account': values['bank_account'],
      'account_name': values['account_name'],
    };

    final api = widget.apiClient ?? ApiClient(baseUrl: apiBase, authToken: token);
    try {
      await api.post('/profile', payload);
      await auth.refreshProfile(baseUrl: apiBase);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bank details updated')),
      );
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            userMessage(
              err,
              fallback: 'Unable to update bank. Please try again.',
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final balance = (_wallet?['balance'] as num?)?.toDouble() ?? 0;

    return ResponsiveScaffold(
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: PremiumHeader(
                      title: 'Wallet',
                      subtitle: 'Manage your earnings and withdrawals',
                      onBack: () => Navigator.pop(context),
                      actions: [
                        IconButton(
                          onPressed: _load,
                          icon: const Icon(Icons.refresh_rounded,
                              color: Colors.white),
                        ),
                      ],
                      bottom: SlideUpItem(
                        index: 0,
                        child: GradientCard(
                          colors: const [
                            AppTheme.primary,
                            AppTheme.primaryDark
                          ],
                          padding: const EdgeInsets.symmetric(
                              horizontal: 24, vertical: 28),
                          child: Column(
                            children: [
                              const Text(
                                'AVAILABLE BALANCE',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.2,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                _formatCurrency(balance),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 42,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -1,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Pending: ${_formatCurrency(_pendingWithdrawals)}',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.6),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 28),
                              Row(
                                children: [
                                  Expanded(
                                    child: _bank != null
                                        ? _HeaderActionButton(
                                            icon: Icons
                                                .account_balance_wallet_rounded,
                                            label: 'Withdraw',
                                            onTap: _showWithdrawDialog,
                                            disabled:
                                                _error != null || balance <= 0,
                                          )
                                        : _HeaderActionButton(
                                            icon: Icons
                                                .account_balance_rounded,
                                            label: 'Add bank account',
                                            onTap: _changeBankAccount,
                                            disabled: _error != null,
                                          ),
                                  ),
                                  if (_bank != null) ...[
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: _HeaderActionButton(
                                        icon: Icons.account_balance_rounded,
                                        label: 'Bank Info',
                                        onTap: _changeBankAccount,
                                        isOutlined: true,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_error != null) ...[
                            SlideUpItem(
                              index: 1,
                              child: Container(
                                padding: const EdgeInsets.all(16),
                                margin: const EdgeInsets.only(bottom: 20),
                                decoration: BoxDecoration(
                                  color: AppTheme.errorLight,
                                  borderRadius:
                                      BorderRadius.circular(AppTheme.rMd),
                                  border: Border.all(
                                      color: AppTheme.error
                                          .withValues(alpha: 0.2)),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.error_outline_rounded,
                                        color: AppTheme.error),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        _error!,
                                        style: const TextStyle(
                                            color: AppTheme.error,
                                            fontWeight: FontWeight.w600),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                          SlideUpItem(
                            index: 2,
                            child: _StatsRow(
                              total: _formatCurrency(_weekTotal),
                              trips: _weekTrips.toString(),
                            ),
                          ),
                          const SizedBox(height: 24),
                          const SizedBox(height: 8),
                          SlideUpItem(
                            index: 5,
                            child: _SectionHeader(
                                title: 'Recent Activity',
                                icon: Icons.history_rounded),
                          ),
                          const SizedBox(height: 12),
                          _WithdrawHistory(withdrawals: _withdrawals),
                          const SizedBox(height: 32),
                          SlideUpItem(
                            index: 6,
                            child: _SectionHeader(
                                title: 'Earning History',
                                icon: Icons.payments_rounded),
                          ),
                          const SizedBox(height: 12),
                          _EarningHistoryList(),
                          const SizedBox(height: 32),
                          SlideUpItem(
                            index: 7,
                            child: _PaymentInfoCard(items: _paymentInfo),
                          ),
                          const SizedBox(height: 48),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _HeaderActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isOutlined;
  final bool disabled;

  const _HeaderActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.isOutlined = false,
    this.disabled = false,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: disabled ? 0.45 : 1,
      child: GestureDetector(
      onTap: disabled ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: isOutlined ? Colors.transparent : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border:
              isOutlined ? Border.all(color: Colors.white24, width: 2) : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 20,
              color: isOutlined ? Colors.white : AppTheme.primary,
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: isOutlined ? Colors.white : AppTheme.primary,
                fontSize: 15,
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final IconData icon;
  const _SectionHeader({required this.title, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 20, color: AppTheme.primary),
        const SizedBox(width: 10),
        Text(
          title,
          style: const TextStyle(
              fontWeight: FontWeight.w800, fontSize: 18, letterSpacing: -0.5),
        ),
      ],
    );
  }
}

// Removed _HeaderCard as it was replaced by PremiumHeader functionally

class _StatsRow extends StatelessWidget {
  final String total;
  final String trips;

  const _StatsRow({required this.total, required this.trips});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _StatCard(label: 'Total Earned', value: total),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _StatCard(label: 'Deliveries', value: trips),
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  final String label;
  final String value;

  const _StatCard({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x08000000),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: AppTheme.muted)),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
          ),
        ],
      ),
    );
  }
}

class _WithdrawHistory extends StatelessWidget {
  final List<Map<String, dynamic>> withdrawals;

  const _WithdrawHistory({required this.withdrawals});

  @override
  Widget build(BuildContext context) {
    if (withdrawals.isEmpty) {
      return SlideUpItem(
        index: 6,
        child: SurfaceCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Icon(Icons.history_rounded,
                  color: AppTheme.muted.withValues(alpha: 0.2), size: 48),
              const SizedBox(height: 16),
              const Text(
                'No transactions yet',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
              ),
              const SizedBox(height: 4),
              const Text(
                'Your withdrawal history will appear here',
                style: TextStyle(color: AppTheme.muted, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      children: [
        for (var i = 0; i < withdrawals.length; i++)
          SlideUpItem(
            index: 6 + i,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: SurfaceCard(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: _badgeColor(withdrawals[i]['status']?.toString())
                            .withValues(alpha: 0.1),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        _statusIcon(withdrawals[i]['status']?.toString()),
                        color:
                            _statusColor(withdrawals[i]['status']?.toString()),
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _formatCurrency((withdrawals[i]['amount'] as num?)
                                    ?.toDouble() ??
                                0),
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 16),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _formatDate(
                                withdrawals[i]['created_at']?.toString()),
                            style: TextStyle(
                                color: AppTheme.muted.withValues(alpha: 0.8),
                                fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color:
                            _statusColor(withdrawals[i]['status']?.toString())
                                .withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        (withdrawals[i]['status'] ?? 'pending')
                            .toString()
                            .toUpperCase(),
                        style: TextStyle(
                          color: _statusColor(
                              withdrawals[i]['status']?.toString()),
                          fontWeight: FontWeight.w800,
                          fontSize: 10,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  IconData _statusIcon(String? status) {
    switch (status?.toLowerCase()) {
      case 'completed':
        return Icons.check_circle_rounded;
      case 'pending':
        return Icons.schedule_rounded;
      case 'failed':
      case 'cancelled':
        return Icons.cancel_rounded;
      default:
        return Icons.help_outline_rounded;
    }
  }

  Color _statusColor(String? status) {
    switch (status?.toLowerCase()) {
      case 'completed':
        return AppTheme.success;
      case 'pending':
        return AppTheme.warning;
      case 'failed':
      case 'cancelled':
        return AppTheme.error;
      default:
        return AppTheme.muted;
    }
  }

  Color _badgeColor(String? status) {
    switch (status?.toLowerCase()) {
      case 'completed':
        return AppTheme.success;
      case 'pending':
        return AppTheme.warning;
      case 'failed':
      case 'cancelled':
        return AppTheme.error;
      default:
        return AppTheme.muted;
    }
  }
}

class _PaymentInfoCard extends StatelessWidget {
  final List<String> items;
  const _PaymentInfoCard({required this.items});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.primarySoft,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Payment Information',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          const SizedBox(height: 12),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                '• $item',
                style: const TextStyle(color: AppTheme.muted),
              ),
            ),
        ],
      ),
    );
  }
}

class _EarningHistoryList extends StatefulWidget {
  @override
  State<_EarningHistoryList> createState() => _EarningHistoryListState();
}

class _EarningHistoryListState extends State<_EarningHistoryList> {
  bool _loading = true;
  List<dynamic> _trips = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final auth = context.read<AuthStore>();
    final token = auth.token;
    if (token == null) return;
    try {
      final client = ApiClient(baseUrl: apiBase, authToken: token);
      final res = await client.get('/driver/trips');
      if (res is Map && res['rides'] is List) {
        if (mounted) {
          setState(() {
            _trips = (res['rides'] as List)
                .where((r) => (r['status'] ?? '').toString() == 'completed')
                .toList();
            _loading = false;
          });
        }
      }
    } catch (e) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
          child: Padding(
              padding: EdgeInsets.all(20), child: CircularProgressIndicator()));
    }
    if (_trips.isEmpty) {
      return SurfaceCard(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Text('No earning history yet',
              style: TextStyle(color: AppTheme.muted)),
        ),
      );
    }

    return Column(
      children: _trips.map((trip) {
        final rawFare = trip['fare'] ?? trip['total'] ?? 0;
        final fare = double.tryParse(rawFare.toString()) ?? 0.0;
        final earnings = fare * 0.85;
        final completedAtStr = trip['completed_at']?.toString();
        final date = completedAtStr != null && completedAtStr.isNotEmpty
            ? DateFormat('MMM d, yyyy').format(DateTime.parse(completedAtStr))
            : '--';

        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          child: SurfaceCard(
            padding: const EdgeInsets.all(16),
            onTap: () {
              Navigator.pushNamed(context, '/ride-completed',
                  arguments: {'ride': trip});
            },
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.primarySoft,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.delivery_dining_rounded,
                      color: AppTheme.primary, size: 20),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Delivery #${trip['id']}',
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 14),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        date,
                        style: const TextStyle(
                            color: AppTheme.muted, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                Text(
                  _formatCurrency(earnings),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: AppTheme.primary,
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}

String _formatCurrency(double amount) {
  final formatter = NumberFormat.currency(symbol: '₦', decimalDigits: 0);
  return formatter.format(amount);
}

String _formatDate(String? iso) {
  if (iso == null) return '';
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return '';
  return DateFormat('MMM d, yyyy').format(parsed);
}
