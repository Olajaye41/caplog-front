import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/api_client.dart';
import '../providers/merchant_provider.dart';
import '../providers/order_queue_provider.dart';
import '../api_config.dart';
import 'package:core/auth_store.dart';
import 'package:core/utils/fcm_utils.dart';
import 'order_queue_screen.dart';

class MerchantDashboardScreen extends StatefulWidget {
  const MerchantDashboardScreen({super.key});

  @override
  State<MerchantDashboardScreen> createState() => _MerchantDashboardScreenState();
}

class _MerchantDashboardScreenState extends State<MerchantDashboardScreen> {
  Map<String, dynamic>? _stats;
  bool _loadingStats = false;

  @override
  void initState() {
    super.initState();
    unawaited(FcmUtils.registerToken());
    _fetchStats();
    context.read<OrderQueueProvider>().init();
    context.read<MerchantProvider>().fetchProfile();
  }

  Future<void> _fetchStats() async {
    setState(() => _loadingStats = true);
    try {
      final token = context.read<AuthStore>().token;
      if (token == null) return;
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      final response = await api.get('/merchant/earnings?period=today');
      setState(() => _stats = response);
    } catch (e) {
      debugPrint('Error fetching stats: $e');
    } finally {
      setState(() => _loadingStats = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final merchant = context.watch<MerchantProvider>();
    final profile = merchant.profile;
    final businessName = profile?.businessName ?? 'Merchant';

    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: Column(
        children: [
          PremiumHeader(
            title: businessName,
            subtitle: merchant.isOpen ? 'Currently accepting orders' : 'Shop is closed',
            onBack: null,
            actions: [
              Row(
                children: [
                  if (merchant.isOpen) PulsingDot(color: AppTheme.success, size: 8),
                  const SizedBox(width: 8),
                  Switch(
                    value: merchant.isOpen,
                    onChanged: (_) => merchant.toggleOpen(),
                    activeColor: Colors.white,
                    activeTrackColor: AppTheme.success.withOpacity(0.5),
                  ),
                ],
              ),
            ],
            bottom: SlideUpItem(
              index: 0,
              child: _buildStatsGrid(),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async {
                await _fetchStats();
                context.read<OrderQueueProvider>().refresh();
                await merchant.fetchProfile();
              },
              displacement: 20,
              color: AppTheme.primary,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 32, 20, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SlideUpItem(
                      index: 2,
                      child: Row(
                        children: [
                          const Icon(Icons.flash_on_rounded, color: AppTheme.primary, size: 20),
                          const SizedBox(width: 12),
                          Text(
                            'Live Order Queue',
                            style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: () => Navigator.pushNamed(context, '/order-history'),
                            icon: const Icon(Icons.history_rounded, size: 18),
                            label: const Text('History'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    SlideUpItem(
                      index: 3,
                      child: const SizedBox(
                        height: 550,
                        child: OrderQueueScreen(isEmbedded: true),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatsGrid() {
    if (_loadingStats) {
      return Row(
        children: [
          Expanded(child: ShimmerLoader(height: 100, radius: AppTheme.rMd)),
          const SizedBox(width: 12),
          Expanded(child: ShimmerLoader(height: 100, radius: AppTheme.rMd)),
        ],
      );
    }

    final todayTotal = _stats?['week_total'] ?? 0.0; // API returns week_total for now
    final currency = _stats?['currency'] ?? '₦';

    return Row(
      children: [
        Expanded(
          child: _DashboardStatMini(
            label: 'Earnings',
            value: '$currency${todayTotal.toStringAsFixed(0)}',
            icon: Icons.account_balance_wallet_rounded,
            color: Colors.white,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _DashboardStatMini(
            label: 'Status',
            value: context.watch<MerchantProvider>().isOpen ? 'Online' : 'Offline',
            icon: Icons.storefront_rounded,
            color: Colors.white,
          ),
        ),
      ],
    );
  }
}

class _DashboardStatMini extends StatelessWidget {
  final String label, value;
  final IconData icon;
  final Color color;

  const _DashboardStatMini({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.15),
        borderRadius: BorderRadius.circular(AppTheme.rMd),
        border: Border.all(color: Colors.white.withOpacity(0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: Colors.white.withOpacity(0.8), size: 16),
              const SizedBox(width: 8),
              Text(
                label,
                style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.5),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}
