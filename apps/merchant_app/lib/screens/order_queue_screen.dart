import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/models/merchant_order.dart';
import 'package:core/user_message.dart';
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
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 800),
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
                      Tab(text: 'Ready'),
                    ],
                  ),
                ),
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

    final isPending = status == 'pending';
    final isRinging = provider.isRinging;

    return RefreshIndicator(
      onRefresh: () async {
        context.read<OrderQueueProvider>().refresh();
      },
      color: AppTheme.primary,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: Column(
            children: [
              if (isPending)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Incoming Orders (${orders.length})',
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.text,
                        ),
                      ),
                      if (isRinging)
                        TextButton.icon(
                          onPressed: () => context.read<OrderQueueProvider>().mute(),
                          icon: const Icon(Icons.volume_off_rounded, size: 18, color: AppTheme.error),
                          label: Text(
                            'Silence',
                            style: GoogleFonts.inter(
                              color: AppTheme.error,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(0, 4, 0, 32),
                  itemCount: orders.length,
                  itemBuilder: (context, index) {
                    final order = orders[index];
                    return SlideUpItem(
                      index: index,
                      child: OrderCard(order: order),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class OrderCard extends StatelessWidget {
  final MerchantOrder order;
  const OrderCard({super.key, required this.order});

  @override
  Widget build(BuildContext context) {
    final timeElapsed = DateTime.now().difference(order.createdAt).inMinutes;
    final canAcceptRx =
        !order.requiresPrescription || order.isPrescriptionApproved;
    // Pre-payment acceptance: enabled as soon as rx is resolved (payment comes later).
    // Standard confirmation: also requires payment to be complete.
    final canAccept = canAcceptRx &&
        (order.isPendingAcceptance ? true : order.isPaid);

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
                  if (order.status == MerchantOrderStatus.pending && order.isPaid) ...[
                    const SizedBox(height: 6),
                    _AutoDeclineCountdown(order: order),
                  ],
                ],
              ),
              StatusPill(
                label: order.isPendingAcceptance
                    ? 'AWAITING ACCEPTANCE'
                    : (order.acceptanceStatus == 'accepted' && !order.isPaid)
                        ? 'AWAITING PAYMENT'
                        : order.status.name.toUpperCase(),
                background: order.isPendingAcceptance
                    ? AppTheme.warningLight
                    : (order.acceptanceStatus == 'accepted' && !order.isPaid)
                        ? AppTheme.infoLight
                        : (order.status == MerchantOrderStatus.pending
                            ? AppTheme.infoLight
                            : AppTheme.warningLight),
                foreground: order.isPendingAcceptance
                    ? AppTheme.warning
                    : (order.acceptanceStatus == 'accepted' && !order.isPaid)
                        ? AppTheme.info
                        : (order.status == MerchantOrderStatus.pending
                            ? AppTheme.info
                            : AppTheme.warning),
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
          if (order.items.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.surfaceElevated,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ...order.items.take(3).map((item) {
                    final hasOpts = item.optionsSummary.isNotEmpty;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Text(
                            '${item.quantity}x ',
                            style: GoogleFonts.inter(
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                              color: AppTheme.primary,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              '${item.name}${hasOpts ? ' (${item.optionsSummary})' : ''}',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: AppTheme.text,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                  if (order.items.length > 3)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        '+${order.items.length - 3} more items',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: AppTheme.muted,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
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
                    onPressed: canAccept
                        ? () {
                            if (order.isPendingAcceptance) {
                              showOrderAcceptDialog(context, order);
                            } else {
                              showOrderConfirmPrepSheet(context, order);
                            }
                          }
                        : () {
                            if (!canAcceptRx) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                      'Pharmacy regulation: You must review and approve the prescription before accepting this order.'),
                                  backgroundColor: AppTheme.warning,
                                ),
                              );
                            } else if (!order.isPaid) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                      'Customer payment is pending. Marketplace orders must be paid online before preparation.'),
                                  backgroundColor: AppTheme.error,
                                ),
                              );
                            }
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: canAccept
                          ? AppTheme.primary
                          : AppTheme.surfaceVariant,
                      foregroundColor: canAccept ? null : AppTheme.muted,
                      elevation: 0,
                    ),
                    child: Text(order.isPendingAcceptance ? 'Accept' : 'Confirm'),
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
                            SnackBar(content: Text(userMessage(e, fallback: 'Unable to update order right now.'))),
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

class _AutoDeclineCountdown extends StatefulWidget {
  final MerchantOrder order;
  const _AutoDeclineCountdown({required this.order});

  @override
  State<_AutoDeclineCountdown> createState() => _AutoDeclineCountdownState();
}

class _AutoDeclineCountdownState extends State<_AutoDeclineCountdown> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final limitMinutes = widget.order.autoDeclineMinutes ??
        (widget.order.requiresPrescription ? 30 : 10);
    final baseTime = widget.order.paidAt ?? widget.order.createdAt;
    final deadline = baseTime.add(Duration(minutes: limitMinutes));
    final remaining = deadline.difference(DateTime.now());
    final isUnder3Min = remaining.inMinutes < 3;
    final isExpired = remaining.isNegative;

    final String text;
    if (isExpired) {
      text = 'Auto-declined (pending sync)';
    } else {
      final m = remaining.inMinutes;
      final s = remaining.inSeconds % 60;
      text = 'Auto-declines in $m:${s.toString().padLeft(2, '0')}';
    }

    final color = isExpired
        ? AppTheme.error
        : (isUnder3Min ? AppTheme.warning : AppTheme.muted);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.timer_outlined, size: 14, color: color),
        const SizedBox(width: 6),
        Text(
          text,
          style: GoogleFonts.inter(
            color: color,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
