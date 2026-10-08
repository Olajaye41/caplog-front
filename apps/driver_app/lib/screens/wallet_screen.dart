import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import 'package:core/wallet_provider.dart';
import 'package:core/auth_store.dart';
import 'package:core/config.dart';
import 'package:core/api_client.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/user_message.dart';

class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key});

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  final _amountController = TextEditingController();
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _refreshWallet();
  }

  Future<void> _refreshWallet() async {
    setState(() => _isLoading = true);
    try {
      final wp = context.read<WalletProvider>();
      await wp.fetch();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(userMessage(e, fallback: 'Failed to load wallet.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wp = context.watch<WalletProvider>();
    final currencyFormat = NumberFormat.currency(symbol: '₦', decimalDigits: 0);

    return ResponsiveScaffold(
      body: Column(
        children: [
          PremiumHeader(
            title: 'My Wallet',
            subtitle: 'Manage your earnings and payments',
            onBack: () => Navigator.pop(context),
            bottom: SlideUpItem(
              index: 0,
              child: GradientCard(
                colors: [AppTheme.primary, AppTheme.primaryDark],
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
                child: Column(
                  children: [
                    const Text(
                      'TOTAL BALANCE',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      currencyFormat.format(wp.balance),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 42,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -1,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        Expanded(
                          child: _WalletActionButton(
                            icon: Icons.add_rounded,
                            label: 'Top Up',
                            onTap: () => _showTopUpDialog(context),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: _WalletActionButton(
                            icon: Icons.account_balance_wallet_rounded,
                            label: 'Withdraw',
                            onTap: () => _showWithdrawDialog(context),
                            isOutlined: true,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _refreshWallet,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
                      children: [
                        const Text(
                          'RECENT TRANSACTIONS',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                            color: AppTheme.muted,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (wp.txs.isEmpty)
                          _EmptyTransactions()
                        else
                          ...wp.txs.map((tx) => SlideUpItem(
                                index: 2,
                                child: _TransactionTile(tx: tx),
                              )),
                        const SizedBox(height: 32),
                        const Text(
                          'EARNING HISTORY',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                            color: AppTheme.muted,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 16),
                        _EarningHistoryList(),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  void _showTopUpDialog(BuildContext context) {
    _amountController.clear();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _ActionSheet(
        title: 'Top Up Wallet',
        subtitle: 'Add funds to your rider wallet',
        controller: _amountController,
        actionLabel: 'Add Funds',
        onAction: (amount) async {
          await context.read<WalletProvider>().topup(amount);
          if (context.mounted) Navigator.pop(context);
        },
      ),
    );
  }

  void _showWithdrawDialog(BuildContext context) {
    _amountController.clear();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _ActionSheet(
        title: 'Withdraw Earnings',
        subtitle: 'Transfer funds to your linked bank account',
        controller: _amountController,
        actionLabel: 'Withdraw Now',
        isWithdraw: true,
        onAction: (amount) async {
          if (amount < 5000) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Minimum withdrawal amount is NGN 5,000'),
              ),
            );
            return;
          }
          await context.read<WalletProvider>().withdraw(amount);
          if (context.mounted) Navigator.pop(context);
        },
      ),
    );
  }
}

class _WalletActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isOutlined;

  const _WalletActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.isOutlined = false,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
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
    );
  }
}

class _TransactionTile extends StatelessWidget {
  final dynamic tx; // Using dynamic here to match WalletTx from core

  const _TransactionTile({required this.tx});

  @override
  Widget build(BuildContext context) {
    final currencyFormat = NumberFormat.currency(symbol: '₦', decimalDigits: 0);
    final isCredit = tx.type == 'credit';
    final date = DateFormat('MMM d, yyyy \u2022 hh:mm a').format(tx.createdAt);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      child: SurfaceCard(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isCredit
                    ? const Color(0xFFE6F4EA)
                    : const Color(0xFFFEE8E7),
                shape: BoxShape.circle,
              ),
              child: Icon(
                isCredit ? Icons.add_rounded : Icons.remove_rounded,
                color: isCredit
                    ? const Color(0xFF1E8E3E)
                    : const Color(0xFFD93025),
                size: 24,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (tx.description != null &&
                            tx.description.toString().isNotEmpty)
                        ? tx.description.toString()
                        : (isCredit ? 'Wallet Top-up' : 'Withdrawal Request'),
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 15),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    date,
                    style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            Text(
              '${isCredit ? '+' : '-'}${currencyFormat.format(tx.amount)}',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 16,
                color: isCredit
                    ? const Color(0xFF1E8E3E)
                    : const Color(0xFFD93025),
              ),
            ),
          ],
        ),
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
      final client = ApiClient(baseUrl: CoreConfig.apiBase, authToken: token);
      final res = await client.get('/driver/trips');
      if (res is Map && res['rides'] is List) {
        setState(() {
          _trips = (res['rides'] as List)
              .where((r) => (r['status'] ?? '').toString() == 'completed')
              .toList();
        });
      }
    } catch (e) {
      debugPrint('Error loading earning history: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_trips.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 40),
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
                  '₦${earnings.toStringAsFixed(0)}',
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

class _EmptyTransactions extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 60),
        child: Column(
          children: [
            Icon(Icons.history_rounded,
                size: 64, color: AppTheme.muted.withValues(alpha: 0.2)),
            const SizedBox(height: 16),
            const Text(
              'No transactions yet',
              style:
                  TextStyle(fontWeight: FontWeight.w700, color: AppTheme.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionSheet extends StatelessWidget {
  final String title;
  final String subtitle;
  final TextEditingController controller;
  final String actionLabel;
  final Function(double) onAction;
  final bool isWithdraw;

  const _ActionSheet({
    required this.title,
    required this.subtitle,
    required this.controller,
    required this.actionLabel,
    required this.onAction,
    this.isWithdraw = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      padding: EdgeInsets.fromLTRB(
          24, 24, 24, MediaQuery.of(context).viewInsets.bottom + 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                  color: AppTheme.border,
                  borderRadius: BorderRadius.circular(2)),
            ),
          ),
          const SizedBox(height: 24),
          Text(title,
              style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.5)),
          const SizedBox(height: 8),
          Text(subtitle,
              style: const TextStyle(color: AppTheme.muted, fontSize: 14)),
          const SizedBox(height: 32),
          TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
            decoration: InputDecoration(
              prefixText: '₦ ',
              hintText: '0.00',
              filled: true,
              fillColor: AppTheme.surfaceSubtle,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide.none),
              contentPadding: const EdgeInsets.all(24),
            ),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () {
                final amount = double.tryParse(controller.text) ?? 0;
                if (isWithdraw && amount < 5000) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Minimum withdrawal amount is NGN 5,000'),
                    ),
                  );
                  return;
                }
                if (amount > 0) onAction(amount);
              },
              child: Text(actionLabel),
            ),
          ),
        ],
      ),
    );
  }
}
