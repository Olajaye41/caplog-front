import 'package:flutter/material.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/models/merchant_order.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../providers/order_queue_provider.dart';

class OrderDetailScreen extends StatelessWidget {
  const OrderDetailScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final order = ModalRoute.of(context)?.settings.arguments as MerchantOrder?;
    if (order == null) return const Scaffold(body: Center(child: Text('Order not found')));

    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: Column(
        children: [
          PremiumHeader(
            title: 'Order #${order.id}',
            subtitle: 'Created on ${_formatDateTime(order.createdAt)}',
            onBack: () => Navigator.pop(context),
            actions: [
              StatusPill(
                label: order.status.name.toUpperCase(),
                background: AppTheme.primarySoft,
                foreground: AppTheme.primary,
              ),
            ],
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SlideUpItem(
                    index: 0,
                    child: _buildSection('Order Progress', [
                      _buildStatusTimeline(order.status),
                    ]),
                  ),
                  if (order.status == MerchantOrderStatus.pending) ...[
                    const SizedBox(height: 24),
                    SlideUpItem(
                      index: 1,
                      child: _buildPendingActions(context, order),
                    ),
                  ],
                  const SizedBox(height: 24),
                  SlideUpItem(
                    index: 2,
                    child: _buildSection('Delivery Info', [
                      _buildInfoRow(Icons.location_on_rounded, 'Address', order.deliveryAddress),
                      if (order.specialInstructions != null && order.specialInstructions!.isNotEmpty) ...[
                        const Divider(height: 24),
                        _buildInfoRow(Icons.note_alt_rounded, 'Instructions', order.specialInstructions!),
                      ],
                    ]),
                  ),
                  const SizedBox(height: 24),
                  SlideUpItem(
                    index: 3,
                    child: _buildSection('Items', [
                      ...order.items.asMap().entries.map((entry) {
                        final item = entry.value;
                        final isLast = entry.key == order.items.length - 1;
                        return Padding(
                          padding: EdgeInsets.only(bottom: isLast ? 0 : 16),
                          child: Row(
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: AppTheme.primarySoft,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  '${item.quantity}x',
                                  style: GoogleFonts.inter(fontWeight: FontWeight.w800, color: AppTheme.primary, fontSize: 13),
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.name,
                                      style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 15),
                                    ),
                                    if (item.notes != null && item.notes!.isNotEmpty)
                                      Text(
                                        item.notes!,
                                        style: TextStyle(color: AppTheme.muted, fontSize: 12),
                                      ),
                                  ],
                                ),
                              ),
                              Text(
                                '₦${(item.price * item.quantity).toStringAsFixed(0)}',
                                style: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 14),
                              ),
                            ],
                          ),
                        );
                      }),
                    ]),
                  ),
                  const SizedBox(height: 24),
                  SlideUpItem(
                    index: 4,
                    child: SurfaceCard(
                      padding: const EdgeInsets.all(20),
                      color: AppTheme.tertiary,
                      child: Column(
                        children: [
                          _buildSummaryRow('Subtotal', '₦${order.subtotal.toStringAsFixed(0)}', Colors.white70),
                          const Divider(height: 24, color: Colors.white10),
                          _buildSummaryRow('Order Amount', '₦${order.total.toStringAsFixed(0)}', Colors.white, isBold: true),
                        ],
                      ),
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

  String _formatDateTime(DateTime dt) {
    return '${dt.day}/${dt.month}/${dt.year} ${dt.hour}:${dt.minute.toString().padLeft(2, '0')}';
  }

  Widget _buildSection(String title, List<Widget> children) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: Text(
            title.toUpperCase(),
            style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w800, color: AppTheme.muted, letterSpacing: 1.1),
          ),
        ),
        SurfaceCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: children,
          ),
        ),
      ],
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: AppTheme.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(color: AppTheme.muted, fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(value, style: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 14)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPendingActions(BuildContext context, MerchantOrder order) {
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => _showDeclineDialog(context, order),
              icon: const Icon(Icons.close_rounded),
              label: const Text('Decline'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.error,
                side: const BorderSide(color: AppTheme.error),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: ElevatedButton.icon(
              onPressed: () => _showConfirmSheet(context, order),
              icon: const Icon(Icons.check_rounded),
              label: const Text('Accept'),
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primary),
            ),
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
              Navigator.pop(context);
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.error),
            child: const Text('Decline'),
          ),
        ],
      ),
    );
  }

  void _showConfirmSheet(BuildContext context, MerchantOrder order) {
    final customCtrl = TextEditingController();
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) {
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(sheetContext).viewInsets.bottom),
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
                const SizedBox(height: 24),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  alignment: WrapAlignment.center,
                  children: [5, 10, 15, 20, 30, 45].map((mins) {
                    return OutlinedButton(
                      onPressed: () {
                        context.read<OrderQueueProvider>().confirmOrder(order.id, mins);
                        Navigator.pop(sheetContext);
                        Navigator.pop(context);
                      },
                      child: Text('$mins min'),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: customCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Custom minutes',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (value) => _submitPrepMinutes(context, sheetContext, order, value),
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () => _submitPrepMinutes(context, sheetContext, order, customCtrl.text),
                  child: const Text('Confirm Order'),
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        );
      },
    );
  }

  void _submitPrepMinutes(
    BuildContext context,
    BuildContext sheetContext,
    MerchantOrder order,
    String value,
  ) {
    final mins = int.tryParse(value);
    if (mins == null || mins <= 0) return;
    context.read<OrderQueueProvider>().confirmOrder(order.id, mins);
    Navigator.pop(sheetContext);
    Navigator.pop(context);
  }

  Widget _buildSummaryRow(String label, String value, Color color, {bool isBold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(color: color, fontSize: 14, fontWeight: isBold ? FontWeight.w800 : FontWeight.w500)),
        Text(value, style: TextStyle(color: color, fontSize: isBold ? 20 : 16, fontWeight: isBold ? FontWeight.w900 : FontWeight.w700)),
      ],
    );
  }

  Widget _buildStatusTimeline(MerchantOrderStatus currentStatus) {
    final statuses = [
      MerchantOrderStatus.pending,
      MerchantOrderStatus.confirmed,
      MerchantOrderStatus.preparing,
      MerchantOrderStatus.readyForPickup,
      MerchantOrderStatus.delivered,
    ];

    return Column(
      children: statuses.map((status) {
        final index = statuses.indexOf(status);
        final currentIndex = statuses.indexOf(currentStatus);
        final isCompleted = index <= currentIndex;
        final isLast = index == statuses.length - 1;
        final isCurrent = index == currentIndex;

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Column(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 500),
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: isCompleted ? AppTheme.success : AppTheme.surfaceVariant,
                    shape: BoxShape.circle,
                    boxShadow: isCurrent ? [BoxShadow(color: AppTheme.success.withOpacity(0.3), blurRadius: 8, spreadRadius: 2)] : null,
                  ),
                  child: isCompleted
                      ? const Icon(Icons.check, size: 14, color: Colors.white)
                      : Container(width: 8, height: 8, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
                ),
                if (!isLast)
                  Container(
                    width: 2,
                    height: 24,
                    color: index < currentIndex ? AppTheme.success : AppTheme.surfaceVariant,
                  ),
              ],
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    status.name.toUpperCase(),
                    style: GoogleFonts.inter(
                      fontWeight: isCompleted ? FontWeight.w800 : FontWeight.w500,
                      color: isCompleted ? AppTheme.text : AppTheme.muted,
                      fontSize: 13,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ],
        );
      }).toList(),
    );
  }
}
