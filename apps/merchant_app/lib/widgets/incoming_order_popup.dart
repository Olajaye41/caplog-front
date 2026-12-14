import 'package:flutter/material.dart';
import 'package:core/theme.dart';
import 'package:core/models/merchant_order.dart';
import 'package:core/services/ringtone_service.dart';

class IncomingOrderPopup extends StatefulWidget {
  final MerchantOrder order;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  const IncomingOrderPopup({
    super.key,
    required this.order,
    required this.onAccept,
    required this.onDecline,
  });

  @override
  State<IncomingOrderPopup> createState() => _IncomingOrderPopupState();
}

class _IncomingOrderPopupState extends State<IncomingOrderPopup> {
  bool _isSilenced = false;

  @override
  void initState() {
    super.initState();
    if (widget.order.isPaid) {
      RingtoneService.start();
    }
  }

  @override
  void dispose() {
    RingtoneService.stop();
    super.dispose();
  }

  void _silence() {
    RingtoneService.stop();
    setState(() => _isSilenced = true);
  }

  void _handleAccept() {
    RingtoneService.stop();
    widget.onAccept();
  }

  void _handleDecline() {
    RingtoneService.stop();
    widget.onDecline();
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    return Container(
      color: Colors.black.withValues(alpha: 0.8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 32),
      child: Center(
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (!_isSilenced && order.isPaid)
                    TextButton.icon(
                      onPressed: _silence,
                      icon: const Icon(Icons.volume_off_rounded,
                          size: 16, color: AppTheme.error),
                      label: const Text(
                        'Silence',
                        style: TextStyle(
                          color: AppTheme.error,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                ],
              ),
              const Icon(Icons.shopping_bag, size: 64, color: AppTheme.primary),
              const SizedBox(height: 16),
              const Text('New Order Received!',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              Text('Order #${order.id}',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(
                  '${order.items.length} items • ₦${order.orderAmount.toStringAsFixed(2)}',
                  style: const TextStyle(color: AppTheme.muted)),
              if (order.items.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: Column(
                    children: order.items.take(3).map((item) {
                      final hasOpts = item.optionsSummary.isNotEmpty;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: [
                            Text(
                              '${item.quantity}x ',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: AppTheme.primary,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                '${item.name}${hasOpts ? ' (${item.optionsSummary})' : ''}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppTheme.text,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
              const SizedBox(height: 32),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _handleDecline,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 16),
                        side: const BorderSide(color: Colors.red),
                        foregroundColor: Colors.red,
                      ),
                      child: const Text('Decline'),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _handleAccept,
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 16),
                        backgroundColor: AppTheme.primary,
                        foregroundColor: Colors.white,
                      ),
                      child: const Text('View & Confirm'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
