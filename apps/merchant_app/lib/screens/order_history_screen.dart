import 'package:core/models/merchant_order.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/utils/error_message.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../providers/order_queue_provider.dart';

class OrderHistoryScreen extends StatefulWidget {
  const OrderHistoryScreen({super.key});

  @override
  State<OrderHistoryScreen> createState() => _OrderHistoryScreenState();
}

class _OrderHistoryScreenState extends State<OrderHistoryScreen> {
  bool _loading = true;
  String? _error;
  List<MerchantOrder> _orders = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final orders = await context.read<OrderQueueProvider>().fetchHistory();
      if (!mounted) return;
      setState(() {
        _orders = orders;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = userFacingError(error);
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        PremiumHeader(
          title: 'Order History',
          subtitle: 'Completed, cancelled, and declined orders',
          onBack: Navigator.canPop(context) ? () => Navigator.maybePop(context) : null,
        ),
        Expanded(
          child: _loading && _orders.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(
                  onRefresh: _load,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 800),
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
                        children: [
                          if (_error != null)
                            NetworkErrorNotice(
                              message: _error!,
                              stale: _orders.isNotEmpty,
                              onRetry: _load,
                              onSignIn: isAuthError(_error)
                                  ? () => Navigator.pushNamed(context, '/login')
                                  : null,
                            ),
                          if (_orders.isEmpty)
                            const _EmptyHistory()
                          else
                            ..._orders.asMap().entries.map(
                                  (entry) => SlideUpItem(
                                    index: entry.key,
                                    child: HistoryOrderCard(order: entry.value),
                                  ),
                                ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

class HistoryOrderCard extends StatelessWidget {
  const HistoryOrderCard({super.key, required this.order});

  final MerchantOrder order;

  @override
  Widget build(BuildContext context) {
    final statusStyle = _statusStyle(order.status);
    return SurfaceCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(18),
      onTap: () =>
          Navigator.pushNamed(context, '/order-detail', arguments: order),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Order #${order.id}',
                  style: GoogleFonts.inter(
                      fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
              StatusPill(
                label: _statusLabel(order.status),
                background: statusStyle.background,
                foreground: statusStyle.foreground,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _InfoChip(
                  icon: Icons.shopping_bag_outlined,
                  label: '${order.items.length} items'),
              const SizedBox(width: 10),
              _InfoChip(
                  icon: Icons.payments_outlined,
                  label: 'NGN ${order.orderAmount.toStringAsFixed(0)}'),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(Icons.schedule_rounded,
                  size: 16, color: AppTheme.muted),
              const SizedBox(width: 6),
              Text(
                _formatDate(order.createdAt),
                style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              const Icon(Icons.chevron_right_rounded, color: AppTheme.muted),
            ],
          ),
        ],
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.surfaceVariant.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppTheme.muted),
          const SizedBox(width: 6),
          Text(label,
              style:
                  const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class _EmptyHistory extends StatelessWidget {
  const _EmptyHistory();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 320,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                color: AppTheme.primarySoft,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.history_rounded,
                  color: AppTheme.primary, size: 42),
            ),
            const SizedBox(height: 18),
            Text(
              'No order history yet',
              style: GoogleFonts.inter(
                  color: AppTheme.muted, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusStyle {
  const _StatusStyle(this.background, this.foreground);
  final Color background;
  final Color foreground;
}

_StatusStyle _statusStyle(MerchantOrderStatus status) {
  return switch (status) {
    MerchantOrderStatus.delivered =>
      const _StatusStyle(Color(0xFFE8F5E9), AppTheme.success),
    MerchantOrderStatus.cancelled ||
    MerchantOrderStatus.declined =>
      const _StatusStyle(Color(0xFFFFEBEE), AppTheme.error),
    _ => const _StatusStyle(AppTheme.primarySoft, AppTheme.primary),
  };
}

String _statusLabel(MerchantOrderStatus status) {
  return switch (status) {
    MerchantOrderStatus.readyForPickup => 'READY',
    MerchantOrderStatus.pickedUp => 'PICKED UP',
    _ => status.name.toUpperCase(),
  };
}

String _formatDate(DateTime date) {
  final day = date.day.toString().padLeft(2, '0');
  final month = date.month.toString().padLeft(2, '0');
  final hour = date.hour.toString().padLeft(2, '0');
  final minute = date.minute.toString().padLeft(2, '0');
  return '$day/$month/${date.year} $hour:$minute';
}
