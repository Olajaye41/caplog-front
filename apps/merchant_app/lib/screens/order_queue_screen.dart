import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/models/merchant_order.dart';
import 'package:google_fonts/google_fonts.dart';
import '../providers/order_queue_provider.dart';
import '../widgets/order_action_sheets.dart';

class OrderQueueScreen extends StatelessWidget {
  final bool isEmbedded;
  const OrderQueueScreen({super.key, this.isEmbedded = false});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          if (!isEmbedded)
            PremiumHeader(
              title: 'Order Queue',
              subtitle: 'Manage and track your active orders',
              onBack: null,
              actions: [
                IconButton(
                  tooltip: 'Order history',
                  onPressed: () =>
                      Navigator.pushNamed(context, '/order-history'),
                  icon: const Icon(Icons.history_rounded, color: Colors.white),
                ),
              ],
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(20, isEmbedded ? 0 : 20, 20, 16),
            child: Container(
              decoration: BoxDecoration(
                color: AppTheme.surfaceVariant.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(AppTheme.rMd),
              ),
              child: TabBar(
                labelColor: AppTheme.primary,
                unselectedLabelColor: AppTheme.muted,
                indicatorSize: TabBarIndicatorSize.tab,
                indicator: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(AppTheme.rMd - 4),
                  boxShadow: AppTheme.shadowSm,
                ),
                dividerColor: Colors.transparent,
                labelStyle: GoogleFonts.inter(
                    fontWeight: FontWeight.w800, fontSize: 13),
                unselectedLabelStyle: GoogleFonts.inter(
                    fontWeight: FontWeight.w600, fontSize: 13),
                tabs: const [
                  Tab(text: 'Incoming'),
                  Tab(text: 'Preparing'),
                  Tab(text: 'Ready for Pickup'),
                ],
              ),
            ),
          ),
          const Expanded(
            child: TabBarView(
              children: [
                _OrderList(status: 'pending'),
                _OrderList(status: 'preparing'),
                _OrderList(status: 'ready'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderList extends StatelessWidget {
  final String status;
  const _OrderList({required this.status});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<OrderQueueProvider>();
    final orders = status == 'pending'
        ? provider.pendingOrders
        : (status == 'preparing'
            ? provider.preparingOrders
            : provider.readyOrders);

    if (orders.isEmpty) {
      return RefreshIndicator(
        onRefresh: () async {
          context.read<OrderQueueProvider>().refresh();
        },
        color: AppTheme.primary,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 60),
            alignment: Alignment.center,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                BounceIn(
                  child: Container(
                    padding: const EdgeInsets.all(20),
                    decoration: const BoxDecoration(
                      color: AppTheme.primarySoft,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.receipt_long_rounded,
                        size: 48, color: AppTheme.primary.withValues(alpha: 0.5)),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'No $status orders',
                  style: GoogleFonts.inter(
                      color: AppTheme.muted,
                      fontSize: 16,
                      fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () async {
        context.read<OrderQueueProvider>().refresh();
      },
      color: AppTheme.primary,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(0, 4, 0, 32),
        itemCount: orders.length,
        itemBuilder: (context, index) {
          final order = orders[index];
          return SlideUpItem(
            index: index,
            child: _OrderCard(order: order),
          );
        },
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  final MerchantOrder order;
  const _OrderCard({required this.order});

  @override
  Widget build(BuildContext context) {
    final timeElapsed = DateTime.now().difference(order.createdAt).inMinutes;

    return SurfaceCard(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      onTap: () =>
          Navigator.pushNamed(context, '/order-detail', arguments: order),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Order #${order.id}',
                    style: GoogleFonts.inter(
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                        letterSpacing: -0.5),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(Icons.access_time_rounded,
                          size: 14,
                          color: timeElapsed > 15
                              ? AppTheme.error
                              : AppTheme.warning),
                      const SizedBox(width: 6),
                      Text(
                        '$timeElapsed min ago',
                        style: GoogleFonts.inter(
                          color: timeElapsed > 15
                              ? AppTheme.error
                              : AppTheme.warning,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              StatusPill(
                label: order.status.name.toUpperCase(),
                background: order.status == MerchantOrderStatus.pending
                    ? AppTheme.infoLight
                    : AppTheme.warningLight,
                foreground: order.status == MerchantOrderStatus.pending
                    ? AppTheme.info
                    : AppTheme.warning,
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              _infoChip(
                  Icons.shopping_bag_outlined, '${order.items.length} items'),
              const SizedBox(width: 12),
              _infoChip(Icons.payments_outlined,
                  '₦${order.orderAmount.toStringAsFixed(0)}'),
            ],
          ),
          const Divider(height: 32),
          Row(
            children: [
              if (order.status == MerchantOrderStatus.pending) ...[
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => showOrderDeclineDialog(context, order),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.error,
                      side: const BorderSide(color: AppTheme.error),
                    ),
                    child: const Text('Decline'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => showOrderConfirmPrepSheet(context, order),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primary,
                      elevation: 0,
                    ),
                    child: const Text('Accept'),
                  ),
                ),
              ] else if (order.status == MerchantOrderStatus.readyForPickup) ...[
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: AppTheme.success.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(AppTheme.rMd),
                      border: Border.all(
                          color: AppTheme.success.withValues(alpha: 0.3)),
                    ),
                    alignment: Alignment.center,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.delivery_dining_rounded,
                            size: 18, color: AppTheme.success),
                        const SizedBox(width: 8),
                        Text(
                          'Awaiting Driver Pickup',
                          style: GoogleFonts.inter(
                              fontWeight: FontWeight.w700,
                              color: AppTheme.success,
                              fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ),
              ] else ...[
                Expanded(
                  child: ElevatedButton(
                    onPressed: () async {
                      try {
                        await context.read<OrderQueueProvider>().markReady(order.id);
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Error: ${e.toString()}')),
                          );
                        }
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.success,
                      elevation: 0,
                    ),
                    child: const Text('Ready for Pickup'),
                  ),
                ),
              ],
              const SizedBox(width: 12),
              IconButton.filledTonal(
                onPressed: () => Navigator.pushNamed(context, '/order-detail',
                    arguments: order),
                icon: const Icon(Icons.chevron_right_rounded),
                style: IconButton.styleFrom(
                  backgroundColor: AppTheme.surfaceVariant,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.rMd)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _infoChip(IconData icon, String label) {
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
          Text(
            label,
            style: GoogleFonts.inter(
                color: AppTheme.text,
                fontSize: 13,
                fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
