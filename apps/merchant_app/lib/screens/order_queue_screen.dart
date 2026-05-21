import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/models/merchant_order.dart';
import 'package:google_fonts/google_fonts.dart';
import '../providers/order_queue_provider.dart';

class OrderQueueScreen extends StatelessWidget {
  final bool isEmbedded;
  const OrderQueueScreen({super.key, this.isEmbedded = false});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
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
                  onPressed: () => Navigator.pushNamed(context, '/order-history'),
                  icon: const Icon(Icons.history_rounded, color: Colors.white),
                ),
              ],
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(20, isEmbedded ? 0 : 20, 20, 16),
            child: Container(
              decoration: BoxDecoration(
                color: AppTheme.surfaceVariant.withOpacity(0.5),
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
                labelStyle: GoogleFonts.inter(fontWeight: FontWeight.w800, fontSize: 13),
                unselectedLabelStyle: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 13),
                tabs: const [
                  Tab(text: 'Incoming'),
                  Tab(text: 'Preparing'),
                ],
              ),
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                _OrderList(status: 'pending'),
                _OrderList(status: 'preparing'),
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
    final orders = status == 'pending' ? provider.pendingOrders : provider.preparingOrders;

    if (orders.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            BounceIn(
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppTheme.primarySoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.receipt_long_rounded, size: 48, color: AppTheme.primary.withOpacity(0.5)),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'No $status orders',
              style: GoogleFonts.inter(color: AppTheme.muted, fontSize: 16, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: EdgeInsets.zero,
      itemCount: orders.length,
      itemBuilder: (context, index) {
        final order = orders[index];
        return SlideUpItem(
          index: index,
          child: _OrderCard(order: order),
        );
      },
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
      onTap: () => Navigator.pushNamed(context, '/order-detail', arguments: order),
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
                    style: GoogleFonts.inter(fontWeight: FontWeight.w800, fontSize: 18, letterSpacing: -0.5),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(Icons.access_time_rounded, size: 14, color: timeElapsed > 15 ? AppTheme.error : AppTheme.warning),
                      const SizedBox(width: 6),
                      Text(
                        '$timeElapsed min ago',
                        style: GoogleFonts.inter(
                          color: timeElapsed > 15 ? AppTheme.error : AppTheme.warning,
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
                background: order.status == MerchantOrderStatus.pending ? AppTheme.infoLight : AppTheme.warningLight,
                foreground: order.status == MerchantOrderStatus.pending ? AppTheme.info : AppTheme.warning,
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              _infoChip(Icons.shopping_bag_outlined, '${order.items.length} items'),
              const SizedBox(width: 12),
              _infoChip(Icons.payments_outlined, '₦${order.total.toStringAsFixed(0)}'),
            ],
          ),
          const Divider(height: 32),
          Row(
            children: [
              if (order.status == MerchantOrderStatus.pending) ...[
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _showDeclineDialog(context, order),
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
                    onPressed: () => _showConfirmSheet(context, order),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primary,
                      elevation: 0,
                    ),
                    child: const Text('Accept'),
                  ),
                ),
              ] else
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => context.read<OrderQueueProvider>().markReady(order.id),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.success,
                      elevation: 0,
                    ),
                    child: const Text('Ready for Pickup'),
                  ),
                ),
              const SizedBox(width: 12),
              IconButton.filledTonal(
                onPressed: () => Navigator.pushNamed(context, '/order-detail', arguments: order),
                icon: const Icon(Icons.chevron_right_rounded),
                style: IconButton.styleFrom(
                  backgroundColor: AppTheme.surfaceVariant,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTheme.rMd)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showDeclineDialog(BuildContext context, MerchantOrder order) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Decline order #${order.id}?'),
        content: const Text('This removes the order from your active queue and notifies the customer.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              context.read<OrderQueueProvider>().declineOrder(order.id);
              Navigator.pop(dialogContext);
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.error),
            child: const Text('Decline'),
          ),
        ],
      ),
    );
  }

  Widget _infoChip(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.surfaceVariant.withOpacity(0.5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppTheme.muted),
          const SizedBox(width: 6),
          Text(
            label,
            style: GoogleFonts.inter(color: AppTheme.text, fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  void _showConfirmSheet(BuildContext context, MerchantOrder order) {
    final TextEditingController customCtrl = TextEditingController();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) {
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
          child: SheetSurface(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 12),
              Text(
                'Preparation Time',
                style: GoogleFonts.inter(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.5),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'How long will it take to prepare this order?',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.muted),
              ),
              const SizedBox(height: 32),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                alignment: WrapAlignment.center,
                children: [5, 10, 15, 20, 30, 45].map((mins) {
                  return InkWell(
                    onTap: () {
                      context.read<OrderQueueProvider>().confirmOrder(order.id, mins);
                      Navigator.pop(context);
                    },
                    borderRadius: BorderRadius.circular(AppTheme.rMd),
                    child: Container(
                      width: 100,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceSubtle,
                        border: Border.all(color: AppTheme.border),
                        borderRadius: BorderRadius.circular(AppTheme.rMd),
                      ),
                      child: Text(
                        '$mins min',
                        style: GoogleFonts.inter(color: AppTheme.primary, fontWeight: FontWeight.w700, fontSize: 16),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 24),
              const Divider(),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: customCtrl,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          hintText: 'Custom mins',
                          filled: true,
                          fillColor: AppTheme.surfaceSubtle,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(AppTheme.rMd),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        ),
                        onSubmitted: (val) {
                          final mins = int.tryParse(val);
                          if (mins != null && mins > 0) {
                            context.read<OrderQueueProvider>().confirmOrder(order.id, mins);
                            Navigator.pop(context);
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    IconButton.filled(
                      onPressed: () {
                        final mins = int.tryParse(customCtrl.text);
                        if (mins != null && mins > 0) {
                          context.read<OrderQueueProvider>().confirmOrder(order.id, mins);
                          Navigator.pop(context);
                        }
                      },
                      icon: const Icon(Icons.check),
                      style: IconButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTheme.rMd)),
                        padding: const EdgeInsets.all(14),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 48),
          ],
        ),
      ),
    );
  },
);
}
}
