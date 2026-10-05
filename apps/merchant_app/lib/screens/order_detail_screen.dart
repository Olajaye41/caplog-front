import 'package:flutter/material.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/models/merchant_order.dart';
import 'package:core/user_message.dart';
import 'package:core/utils/money.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../providers/order_queue_provider.dart';
import '../widgets/order_action_sheets.dart';

class OrderDetailScreen extends StatelessWidget {
  const OrderDetailScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final initialOrder =
        ModalRoute.of(context)?.settings.arguments as MerchantOrder?;
    if (initialOrder == null) {
      return Scaffold(
        backgroundColor: AppTheme.bg,
        body: Column(
          children: [
            PremiumHeader(
              title: 'Order Details',
              subtitle: 'No order selected',
              onBack: Navigator.canPop(context) ? () => Navigator.maybePop(context) : null,
            ),
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.receipt_long_outlined,
                          size: 64, color: AppTheme.muted.withValues(alpha: 0.5)),
                      const SizedBox(height: 16),
                      const Text('No order selected',
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.text)),
                      const SizedBox(height: 8),
                      const Text(
                        'Select an order from the queue to view full details.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: AppTheme.muted),
                      ),
                      const SizedBox(height: 24),
                      ElevatedButton.icon(
                        onPressed: () {
                          if (Navigator.canPop(context)) {
                            Navigator.pop(context);
                          } else {
                            Navigator.pushReplacementNamed(context, '/orders');
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: const Icon(Icons.arrow_back_rounded, size: 18),
                        label: const Text('Back to Queue', style: TextStyle(fontWeight: FontWeight.w700)),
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

    final queueProvider = context.watch<OrderQueueProvider>();
    final order = queueProvider.pendingOrders.firstWhere(
      (o) => o.id == initialOrder.id,
      orElse: () => queueProvider.preparingOrders.firstWhere(
        (o) => o.id == initialOrder.id,
        orElse: () => queueProvider.readyOrders.firstWhere(
          (o) => o.id == initialOrder.id,
          orElse: () => initialOrder,
        ),
      ),
    );

    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: Column(
        children: [
          PremiumHeader(
            title: 'Order #${order.id}',
            subtitle: 'Created on ${_formatDateTime(order.createdAt)}',
            onBack: () => Navigator.maybePop(context),
            actions: [
              StatusPill(
                label: order.isPaid ? 'PAID' : 'PAYMENT PENDING',
                background:
                    order.isPaid ? AppTheme.successLight : AppTheme.errorLight,
                foreground: order.isPaid ? AppTheme.success : AppTheme.error,
              ),
              const SizedBox(width: 8),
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
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 800),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  SlideUpItem(
                    index: 0,
                    child: _buildSection('Order Progress', [
                      _buildStatusTimeline(order.status),
                    ]),
                  ),
                  if (order.requiresPrescription) ...[
                    const SizedBox(height: 24),
                    SlideUpItem(
                      index: 1,
                      child: _buildPrescriptionSection(context, order),
                    ),
                  ],
                  if (order.status == MerchantOrderStatus.pending) ...[
                    const SizedBox(height: 24),
                    SlideUpItem(
                      index: 2,
                      child: _buildPendingActions(context, order),
                    ),
                  ],
                  const SizedBox(height: 24),
                  SlideUpItem(
                    index: 3,
                    child: _buildSection('Delivery Info', [
                      _buildInfoRow(Icons.location_on_rounded, 'Address',
                          order.deliveryAddress),
                      if (order.specialInstructions != null &&
                          order.specialInstructions!.isNotEmpty) ...[
                        const Divider(height: 24),
                        _buildInfoRow(Icons.note_alt_rounded, 'Instructions',
                            order.specialInstructions!),
                      ],
                    ]),
                  ),
                  const SizedBox(height: 24),
                  SlideUpItem(
                    index: 4,
                    child: _buildSection('Items', [
                      ...order.items.asMap().entries.map((entry) {
                        final item = entry.value;
                        final isLast = entry.key == order.items.length - 1;
                        final isRx = item.itemSnapshot?['requires_prescription'] ==
                                true ||
                            (item.itemSnapshot?['metadata'] is Map &&
                                item.itemSnapshot!['metadata']
                                        ['requires_prescription'] ==
                                    true);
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
                                  style: GoogleFonts.inter(
                                      fontWeight: FontWeight.w800,
                                      color: AppTheme.primary,
                                      fontSize: 13),
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            item.name,
                                            style: GoogleFonts.inter(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 15),
                                          ),
                                        ),
                                        if (isRx)
                                          Container(
                                            margin:
                                                const EdgeInsets.only(left: 6),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: AppTheme.errorLight,
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              'Rx Required',
                                              style: GoogleFonts.inter(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w800,
                                                color: AppTheme.error,
                                              ),
                                            ),
                                          ),
                                        if (!item.requiresPrep)
                                          Container(
                                            margin:
                                                const EdgeInsets.only(left: 6),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: AppTheme.success
                                                  .withValues(alpha: 0.12),
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              'Ready (0m)',
                                              style: GoogleFonts.inter(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                                color: AppTheme.success,
                                              ),
                                            ),
                                          )
                                        else if (item.prepTimeMinutes > 0)
                                          Container(
                                            margin:
                                                const EdgeInsets.only(left: 6),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: AppTheme.primarySoft,
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              '${item.prepTimeMinutes}m prep',
                                              style: GoogleFonts.inter(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                                color: AppTheme.primary,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    if (item.optionsSummary.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: AppTheme.primarySoft,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          item.optionsSummary,
                                          style: GoogleFonts.inter(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: AppTheme.primary,
                                          ),
                                        ),
                                      ),
                                    ],
                                    if (item.notes != null &&
                                        item.notes!.trim().isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Row(
                                        children: [
                                          const Icon(Icons.notes_rounded,
                                              size: 13, color: AppTheme.muted),
                                          const SizedBox(width: 4),
                                          Expanded(
                                            child: Text(
                                              item.notes!,
                                              style: GoogleFonts.inter(
                                                color: AppTheme.muted,
                                                fontSize: 12,
                                                fontStyle: FontStyle.italic,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              Text(
                                formatNaira(item.price * item.quantity),
                                style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w600, fontSize: 14),
                              ),
                            ],
                          ),
                        );
                      }),
                    ]),
                  ),
                  const SizedBox(height: 24),
                  SlideUpItem(
                    index: 5,
                    child: SurfaceCard(
                      padding: const EdgeInsets.all(20),
                      color: AppTheme.tertiary,
                      child: Column(
                        children: [
                          _buildSummaryRow(
                              'Merchandise value',
                              formatNaira(order.orderAmount),
                              Colors.white,
                              isBold: true),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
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
            style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: AppTheme.muted,
                letterSpacing: 1.1),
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

  Widget _buildPrescriptionSection(BuildContext context, MerchantOrder order) {
    Color badgeBg;
    Color badgeFg;
    String badgeText;
    IconData badgeIcon;

    switch (order.prescriptionStatus) {
      case 'approved':
        badgeBg = AppTheme.successLight;
        badgeFg = AppTheme.success;
        badgeText = 'APPROVED';
        badgeIcon = Icons.check_circle_rounded;
        break;
      case 'rejected':
        badgeBg = AppTheme.errorLight;
        badgeFg = AppTheme.error;
        badgeText = 'REJECTED';
        badgeIcon = Icons.cancel_rounded;
        break;
      default:
        badgeBg = AppTheme.warningLight;
        badgeFg = AppTheme.warning;
        badgeText = 'PENDING REVIEW';
        badgeIcon = Icons.pending_actions_rounded;
        break;
    }

    final hasPhoto = order.prescriptionPhotoUrl != null &&
        order.prescriptionPhotoUrl!.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: Row(
            children: [
              const Icon(Icons.medical_services_rounded,
                  size: 16, color: AppTheme.primary),
              const SizedBox(width: 8),
              Text(
                'PRESCRIPTION VERIFICATION',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.muted,
                  letterSpacing: 1.1,
                ),
              ),
              const Spacer(),
              StatusPill(
                label: badgeText,
                background: badgeBg,
                foreground: badgeFg,
              ),
            ],
          ),
        ),
        SurfaceCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (order.prescriptionStatus == 'approved') ...[
                Row(
                  children: [
                    Icon(badgeIcon, color: badgeFg, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Prescription verified and approved by pharmacist.',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.success,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
              ] else if (order.prescriptionStatus == 'rejected') ...[
                Row(
                  children: [
                    Icon(badgeIcon, color: badgeFg, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Prescription rejected. Order cannot be fulfilled.',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.error,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
              ] else ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.warningLight,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                        color: AppTheme.warning.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.warning_amber_rounded,
                          color: AppTheme.warning, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Pharmacist review required before accepting this order.',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF92400E),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Prescription Photo Preview
              if (hasPhoto) ...[
                GestureDetector(
                  onTap: () => _viewFullPrescription(
                      context, order.prescriptionPhotoUrl!),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Stack(
                      alignment: Alignment.bottomRight,
                      children: [
                        Image.network(
                          order.prescriptionPhotoUrl!,
                          height: 180,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          errorBuilder: (ctx, err, stack) => Container(
                            height: 120,
                            width: double.infinity,
                            color: AppTheme.surfaceVariant,
                            alignment: Alignment.center,
                            child: const Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.broken_image_rounded,
                                    color: AppTheme.muted, size: 36),
                                SizedBox(height: 6),
                                Text(
                                  'Unable to load prescription image',
                                  style: TextStyle(
                                      color: AppTheme.muted, fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Container(
                          margin: const EdgeInsets.all(10),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.zoom_in_rounded,
                                  color: Colors.white, size: 16),
                              SizedBox(width: 4),
                              Text(
                                'Tap to inspect',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ] else ...[
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceVariant.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.no_photography_outlined,
                          color: AppTheme.muted, size: 24),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'No prescription photo was provided with this order.',
                          style:
                              TextStyle(color: AppTheme.muted, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Pharmacist Notes (if existing)
              if (order.pharmacistNotes != null &&
                  order.pharmacistNotes!.isNotEmpty) ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceSubtle,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Pharmacist Notes:',
                        style: GoogleFonts.inter(
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                          color: AppTheme.muted,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        order.pharmacistNotes!,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          color: AppTheme.text,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Review Action Buttons (if order is pending)
              if (order.status == MerchantOrderStatus.pending) ...[
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () =>
                            _promptPrescriptionRejection(context, order),
                        icon: const Icon(Icons.cancel_outlined, size: 18),
                        label: Text(order.prescriptionStatus == 'rejected'
                            ? 'Rejection Notes'
                            : 'Reject Rx'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppTheme.error,
                          side: const BorderSide(color: AppTheme.error),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: order.prescriptionStatus == 'approved'
                            ? null
                            : () => _confirmPrescriptionApproval(
                                context, order),
                        icon: const Icon(Icons.check_circle_outline, size: 18),
                        label: Text(order.prescriptionStatus == 'approved'
                            ? 'Rx Approved'
                            : 'Approve Rx'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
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
              Text(label,
                  style: const TextStyle(
                      color: AppTheme.muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(value,
                  style: GoogleFonts.inter(
                      fontWeight: FontWeight.w600, fontSize: 14)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPendingActions(BuildContext context, MerchantOrder order) {
    final canAcceptRx =
        !order.requiresPrescription || order.isPrescriptionApproved;
    // Pre-payment acceptance orders are not yet paid — canAccept must mirror the
    // queue card logic so the merchant can accept before the customer pays.
    final canAccept =
        canAcceptRx && (order.isPendingAcceptance ? true : order.isPaid);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!order.isPaid && !order.isPendingAcceptance) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: AppTheme.errorLight,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                  color: AppTheme.error.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                const Icon(Icons.payment_rounded,
                    color: AppTheme.error, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Customer payment is pending. Orders must be paid online before you can accept and prepare.',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.error,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (order.requiresPrescription && !order.isPrescriptionApproved) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: AppTheme.warningLight,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                  color: AppTheme.warning.withValues(alpha: 0.4)),
            ),
            child: Row(
              children: [
                const Icon(Icons.lock_clock_rounded,
                    color: AppTheme.warning, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Order confirmation is locked until prescription is reviewed and approved above.',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF92400E),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        SurfaceCard(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () =>
                      showOrderDeclineDialog(context, order, popCallerOnSuccess: true),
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
                  onPressed: canAccept
                      ? () => order.isPendingAcceptance
                          ? showOrderAcceptDialog(context, order,
                              popCallerOnSuccess: true)
                          : showOrderConfirmPrepSheet(context, order,
                              popCallerOnSuccess: true)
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
                  icon: Icon(canAccept
                      ? Icons.check_rounded
                      : Icons.lock_outline_rounded),
                  label: const Text('Accept'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: canAccept
                        ? AppTheme.primary
                        : AppTheme.surfaceVariant,
                    foregroundColor:
                        canAccept ? Colors.white : AppTheme.muted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _viewFullPrescription(BuildContext context, String imageUrl) {
    showDialog(
      context: context,
      builder: (dialogCtx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          alignment: Alignment.topRight,
          children: [
            Container(
              decoration: BoxDecoration(
                color: Colors.black,
                borderRadius: BorderRadius.circular(16),
              ),
              clipBehavior: Clip.antiAlias,
              child: InteractiveViewer(
                minScale: 0.5,
                maxScale: 4.0,
                child: Image.network(
                  imageUrl,
                  fit: BoxFit.contain,
                  errorBuilder: (ctx, err, stack) => const Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: Text(
                        'Failed to load prescription image',
                        style: TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              onPressed: () => Navigator.pop(dialogCtx),
              icon: const CircleAvatar(
                radius: 18,
                backgroundColor: Colors.black54,
                child: Icon(Icons.close, color: Colors.white, size: 20),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmPrescriptionApproval(
      BuildContext context, MerchantOrder order) {
    final notesCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text('Approve Prescription for Order #${order.id}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'By approving, you certify that the uploaded prescription meets standard pharmacy dispense regulations.',
              style: TextStyle(fontSize: 13, color: AppTheme.muted),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: notesCtrl,
              decoration: const InputDecoration(
                labelText: 'Pharmacist Notes (optional)',
                hintText: 'e.g., Verified dosage and supply',
                border: OutlineInputBorder(),
              ),
              maxLines: 2,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              try {
                await context.read<OrderQueueProvider>().reviewPrescription(
                      order.id,
                      'approved',
                      notes: notesCtrl.text.trim().isNotEmpty
                          ? notesCtrl.text.trim()
                          : null,
                    );
                if (!dialogCtx.mounted) return;
                Navigator.pop(dialogCtx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Prescription approved successfully.'),
                      backgroundColor: AppTheme.success,
                    ),
                  );
                }
              } catch (e) {
                if (!dialogCtx.mounted) return;
                ScaffoldMessenger.of(dialogCtx).showSnackBar(
                  SnackBar(
                    content: Text(userMessage(e, fallback: 'Failed to approve prescription.')),
                    backgroundColor: AppTheme.error,
                  ),
                );
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primary),
            child: const Text('Approve'),
          ),
        ],
      ),
    );
  }

  void _promptPrescriptionRejection(
      BuildContext context, MerchantOrder order) {
    final notesCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text('Reject Prescription for Order #${order.id}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Please provide a clear reason for rejecting the prescription so the customer can be notified to re-upload.',
              style: TextStyle(fontSize: 13, color: AppTheme.muted),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: notesCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Rejection Reason / Notes *',
                hintText:
                    'e.g., Illegible photo, expired date, dosage mismatch',
                border: OutlineInputBorder(),
              ),
              maxLines: 3,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final reason = notesCtrl.text.trim();
              if (reason.isEmpty) {
                ScaffoldMessenger.of(dialogCtx).showSnackBar(
                  const SnackBar(
                    content: Text('Please enter a rejection reason.'),
                    backgroundColor: AppTheme.error,
                  ),
                );
                return;
              }
              try {
                await context.read<OrderQueueProvider>().reviewPrescription(
                      order.id,
                      'rejected',
                      notes: reason,
                    );
                if (!dialogCtx.mounted) return;
                Navigator.pop(dialogCtx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content:
                          Text('Prescription rejected and customer notified.'),
                      backgroundColor: AppTheme.error,
                    ),
                  );
                }
              } catch (e) {
                if (!dialogCtx.mounted) return;
                ScaffoldMessenger.of(dialogCtx).showSnackBar(
                  SnackBar(
                    content: Text(userMessage(e, fallback: 'Failed to reject prescription.')),
                    backgroundColor: AppTheme.error,
                  ),
                );
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.error),
            child: const Text('Reject Rx'),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryRow(String label, String value, Color color,
      {bool isBold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label,
            style: TextStyle(
                color: color,
                fontSize: 14,
                fontWeight: isBold ? FontWeight.w800 : FontWeight.w500)),
        Text(value,
            style: TextStyle(
                color: color,
                fontSize: isBold ? 20 : 16,
                fontWeight: isBold ? FontWeight.w900 : FontWeight.w700)),
      ],
    );
  }

  Widget _buildStatusTimeline(MerchantOrderStatus currentStatus) {
    final statuses = [
      MerchantOrderStatus.pending,
      MerchantOrderStatus.confirmed,
      MerchantOrderStatus.preparing,
      MerchantOrderStatus.readyForPickup,
      MerchantOrderStatus.pickedUp,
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
                    color: isCompleted
                        ? AppTheme.success
                        : AppTheme.surfaceVariant,
                    shape: BoxShape.circle,
                    boxShadow: isCurrent
                        ? [
                            BoxShadow(
                                color: AppTheme.success.withValues(alpha: 0.3),
                                blurRadius: 8,
                                spreadRadius: 2)
                          ]
                        : null,
                  ),
                  child: isCompleted
                      ? const Icon(Icons.check, size: 14, color: Colors.white)
                      : Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                              color: Colors.white, shape: BoxShape.circle)),
                ),
                if (!isLast)
                  Container(
                    width: 2,
                    height: 24,
                    color: index < currentIndex
                        ? AppTheme.success
                        : AppTheme.surfaceVariant,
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
                      fontWeight:
                          isCompleted ? FontWeight.w800 : FontWeight.w500,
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
