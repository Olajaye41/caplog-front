import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/api_client.dart';
import '../providers/merchant_provider.dart';
import '../providers/order_queue_provider.dart';
import '../api_config.dart';
import 'package:core/auth_store.dart';
import 'package:core/utils/fcm_utils.dart';
import 'package:core/utils/error_message.dart';
import 'package:core/models/merchant_order.dart';
import 'order_queue_screen.dart';
import 'order_history_screen.dart';

class MerchantDashboardScreen extends StatefulWidget {
  const MerchantDashboardScreen({super.key});

  @override
  State<MerchantDashboardScreen> createState() =>
      _MerchantDashboardScreenState();
}

class _MerchantDashboardScreenState extends State<MerchantDashboardScreen> {
  Map<String, dynamic>? _stats;
  bool _loadingStats = false;
  String? _statsError;
  int _selectedQueueTab = 0; // 0: Incoming, 1: Preparing, 2: Ready

  @override
  void initState() {
    super.initState();
    unawaited(FcmUtils.registerToken());
    _fetchStats();
    context.read<OrderQueueProvider>().init();
    context.read<MerchantProvider>().fetchProfile();
  }

  Future<void> _fetchStats() async {
    if (!mounted) return;
    setState(() {
      _loadingStats = true;
      _statsError = null;
    });
    try {
      final token = context.read<AuthStore>().token;
      if (token == null) {
        if (mounted) _statsError = 'Not authenticated';
        return;
      }
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      final response = await api.get('/merchant/earnings?period=today');
      if (!mounted) return;
      setState(() => _stats = response);
    } catch (e) {
      debugPrint('Error fetching stats: $e');
      if (mounted) setState(() => _statsError = userFacingError(e));
    } finally {
      if (mounted) setState(() => _loadingStats = false);
    }
  }

  Future<void> _reloadAll() async {
    await Future.wait([
      _fetchStats(),
      context
          .read<OrderQueueProvider>()
          .fetchHistory()
          .catchError((_) => <MerchantOrder>[]),
      context.read<MerchantProvider>().fetchProfile().catchError((_) => null),
    ]);
    if (mounted) {
      context.read<OrderQueueProvider>().refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final merchant = context.watch<MerchantProvider>();
    final queue = context.watch<OrderQueueProvider>();
    final profile = merchant.profile;
    final businessName = profile?.businessName ?? 'Merchant';

    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: Column(
        children: [
          PremiumHeader(
            title: businessName,
            subtitle: merchant.isOpen
                ? 'Currently accepting orders'
                : 'Shop is closed',
            onBack: null,
            actions: [
              IconButton(
                tooltip: 'Order history',
                onPressed: () =>
                    Navigator.pushNamed(context, '/order-history'),
                icon: const Icon(Icons.history_rounded, color: Colors.white),
              ),
              const SizedBox(width: 4),
              Row(
                children: [
                  if (merchant.isOpen)
                    const PulsingDot(color: AppTheme.success, size: 8),
                  const SizedBox(width: 8),
                  Switch(
                    value: merchant.isOpen,
                    onChanged: (_) => merchant.toggleOpen(),
                    activeThumbColor: Colors.white,
                    activeTrackColor: AppTheme.success.withValues(alpha: 0.5),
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
              onRefresh: _reloadAll,
              color: AppTheme.primary,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 48),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 800),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildActiveOrdersSection(queue),
                        const SizedBox(height: 28),
                        _buildRecentHistorySection(queue),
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

  Widget _buildActiveOrdersSection(OrderQueueProvider queue) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.receipt_long_rounded,
                color: AppTheme.primary, size: 20),
            const SizedBox(width: 8),
            Text(
              'Active Orders',
              style: GoogleFonts.inter(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppTheme.text,
              ),
            ),
            const Spacer(),
            if (queue.isRinging)
              TextButton.icon(
                onPressed: () => queue.mute(),
                icon: const Icon(Icons.volume_off_rounded,
                    size: 16, color: AppTheme.error),
                label: Text(
                  'Silence',
                  style: GoogleFonts.inter(
                    color: AppTheme.error,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: AppTheme.surfaceVariant.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(AppTheme.rMd),
          ),
          padding: const EdgeInsets.all(4),
          child: Row(
            children: [
              _buildTabItem(0, 'Incoming', queue.pendingOrders.length),
              _buildTabItem(1, 'Preparing', queue.preparingOrders.length),
              _buildTabItem(2, 'Ready', queue.readyOrders.length),
            ],
          ),
        ),
        _buildActiveTabContent(queue),
      ],
    );
  }

  Widget _buildTabItem(int index, String title, int count) {
    final isSelected = _selectedQueueTab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _selectedQueueTab = index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(AppTheme.rMd - 4),
            boxShadow: isSelected ? AppTheme.shadowSm : null,
          ),
          child: Center(
            child: Text(
              '$title ($count)',
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                color: isSelected ? AppTheme.primary : AppTheme.muted,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActiveTabContent(OrderQueueProvider queue) {
    final currentOrders = _selectedQueueTab == 0
        ? queue.pendingOrders
        : (_selectedQueueTab == 1
            ? queue.preparingOrders
            : queue.readyOrders);
    final currentStatusLabel = _selectedQueueTab == 0
        ? 'incoming'
        : (_selectedQueueTab == 1 ? 'preparing' : 'ready');

    if (currentOrders.isEmpty) {
      return SurfaceCard(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
        child: Center(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                _selectedQueueTab == 0
                    ? Icons.inbox_rounded
                    : (_selectedQueueTab == 1
                        ? Icons.outdoor_grill_rounded
                        : Icons.check_circle_outline_rounded),
                size: 20,
                color: AppTheme.muted,
              ),
              const SizedBox(width: 8),
              Text(
                'No $currentStatusLabel orders',
                style: GoogleFonts.inter(
                  color: AppTheme.muted,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        const SizedBox(height: 12),
        ...currentOrders.asMap().entries.map(
              (entry) => SlideUpItem(
                index: entry.key,
                child: OrderCard(order: entry.value),
              ),
            ),
      ],
    );
  }

  Widget _buildRecentHistorySection(OrderQueueProvider queue) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.history_rounded,
                color: AppTheme.primary, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Recent Order History',
                style: GoogleFonts.inter(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.text,
                ),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pushNamed(context, '/order-history'),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'View All',
                    style: GoogleFonts.inter(
                      color: AppTheme.primary,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.arrow_forward_rounded,
                      size: 14, color: AppTheme.primary),
                ],
              ),
            ),
          ],
        ),
        if (queue.isLoadingHistory && queue.historyOrders.isEmpty)
          const Column(
            children: [
              SizedBox(height: 12),
              ShimmerLoader(height: 90, radius: AppTheme.rMd),
              SizedBox(height: 12),
              ShimmerLoader(height: 90, radius: AppTheme.rMd),
            ],
          )
        else if (queue.historyError != null && queue.historyOrders.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: NetworkErrorNotice(
              message: queue.historyError!,
              onRetry: () => queue.fetchHistory(),
              onSignIn: isAuthError(queue.historyError)
                  ? () => Navigator.pushNamed(context, '/login')
                  : null,
            ),
          )
        else if (queue.historyOrders.isEmpty)
          SurfaceCard(
            margin: const EdgeInsets.only(top: 12),
            padding:
                const EdgeInsets.symmetric(vertical: 24, horizontal: 20),
            child: Center(
              child: Column(
                children: [
                  Icon(
                    Icons.history_toggle_off_rounded,
                    size: 32,
                    color: AppTheme.muted.withValues(alpha: 0.6),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'No recent order history yet',
                    style: GoogleFonts.inter(
                      color: AppTheme.muted,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Completed, delivered, and cancelled orders will appear here.',
                    style: GoogleFonts.inter(
                      color: AppTheme.muted.withValues(alpha: 0.7),
                      fontSize: 12,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          )
        else
          Column(
            children: [
              const SizedBox(height: 12),
              ...queue.historyOrders.take(5).map(
                    (order) => HistoryOrderCard(order: order),
                  ),
              if (queue.historyOrders.length > 5) ...[
                const SizedBox(height: 6),
                Center(
                  child: TextButton.icon(
                    onPressed: () =>
                        Navigator.pushNamed(context, '/order-history'),
                    icon: const Icon(Icons.history_rounded, size: 16),
                    label: Text(
                      'View all ${queue.historyOrders.length} orders in history',
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        color: AppTheme.primary,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
      ],
    );
  }

  Widget _buildStatsGrid() {
    if (_loadingStats && _stats == null) {
      return const Row(
        children: [
          Expanded(child: ShimmerLoader(height: 100, radius: AppTheme.rMd)),
          SizedBox(width: 12),
          Expanded(child: ShimmerLoader(height: 100, radius: AppTheme.rMd)),
        ],
      );
    }

    final hasToday = _stats?['today_total'] != null;
    final num earningsAmount =
        (hasToday ? _stats!['today_total'] : _stats?['week_total']) ?? 0.0;
    final earningsLabel = hasToday ? "Today's Earnings" : "This Week's Earnings";
    final currency = _stats?['currency'] ?? '₦';

    final content = Row(
      children: [
        Expanded(
          child: _DashboardStatMini(
            label: earningsLabel,
            value: '$currency${earningsAmount.toStringAsFixed(0)}',
            icon: Icons.account_balance_wallet_rounded,
            color: Colors.white,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _DashboardStatMini(
            label: 'Status',
            value:
                context.watch<MerchantProvider>().isOpen ? 'Online' : 'Offline',
            icon: Icons.storefront_rounded,
            color: Colors.white,
          ),
        ),
      ],
    );
    if (_statsError == null) return content;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppTheme.rMd),
            boxShadow: AppTheme.shadowSm,
          ),
          child: NetworkErrorNotice(
            message: _statsError!,
            stale: _stats != null,
            onRetry: _fetchStats,
            onSignIn: isAuthError(_statsError)
                ? () => Navigator.pushNamed(context, '/login')
                : null,
          ),
        ),
        if (_stats != null) ...[
          const SizedBox(height: 12),
          content,
        ],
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
        color: Colors.white.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(AppTheme.rMd),
        border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: Colors.white.withValues(alpha: 0.8), size: 16),
              const SizedBox(width: 8),
              Text(
                label,
                style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.5),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(
                color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}
