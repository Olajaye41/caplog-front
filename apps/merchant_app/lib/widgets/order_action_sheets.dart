import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/models/merchant_order.dart';
import 'package:core/user_message.dart';
import '../providers/order_queue_provider.dart';

/// Simple confirm dialog for the pre-payment acceptance step.
/// This is distinct from [showOrderConfirmPrepSheet] which sets prep time and confirms preparation.
void showOrderAcceptDialog(
  BuildContext context,
  MerchantOrder order, {
  bool popCallerOnSuccess = false,
}) {
  showDialog(
    context: context,
    builder: (dialogContext) {
      bool isSubmitting = false;
      return StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Accept order #${order.id}?'),
          content: const Text(
              'The customer will be notified and asked to complete their payment.'),
          actions: [
            TextButton(
              onPressed: isSubmitting ? null : () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: isSubmitting
                  ? null
                  : () async {
                      setDialogState(() => isSubmitting = true);
                      try {
                        await context.read<OrderQueueProvider>().acceptOrder(order.id);
                        if (!dialogContext.mounted) return;
                        Navigator.pop(dialogContext);
                        if (popCallerOnSuccess && context.mounted) {
                          Navigator.pop(context);
                        }
                      } catch (error) {
                        if (!dialogContext.mounted) return;
                        setDialogState(() => isSubmitting = false);
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          SnackBar(
                            content: Text(
                              userMessage(error, fallback: 'Unable to accept order. Please try again.'),
                            ),
                          ),
                        );
                      }
                    },
              child: isSubmitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Accept'),
            ),
          ],
        ),
      );
    },
  );
}

void showOrderDeclineDialog(
  BuildContext context,
  MerchantOrder order, {
  bool popCallerOnSuccess = false,
}) {
  showDialog(
    context: context,
    builder: (dialogContext) {
      bool isSubmitting = false;
      return StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Decline order #${order.id}?'),
          content: const Text(
              'This removes the order from your active queue and notifies the customer.'),
          actions: [
            TextButton(
              onPressed: isSubmitting ? null : () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: isSubmitting
                  ? null
                  : () async {
                      setDialogState(() => isSubmitting = true);
                      try {
                        await context.read<OrderQueueProvider>().declineOrder(order.id);
                        if (!dialogContext.mounted) return;
                        Navigator.pop(dialogContext);
                        if (popCallerOnSuccess && context.mounted) {
                          Navigator.pop(context);
                        }
                      } catch (error) {
                        if (!dialogContext.mounted) return;
                        setDialogState(() => isSubmitting = false);
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          SnackBar(
                            content: Text(
                              userMessage(
                                error,
                                fallback: 'Unable to decline order. Please try again.',
                              ),
                            ),
                          ),
                        );
                      }
                    },
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.error),
              child: isSubmitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('Decline'),
            ),
          ],
        ),
      );
    },
  );
}

void showOrderConfirmPrepSheet(
  BuildContext context,
  MerchantOrder order, {
  bool popCallerOnSuccess = false,
}) {
  final TextEditingController customCtrl = TextEditingController(
    text: order.suggestedPrepMinutes > 0 &&
            ![5, 10, 15, 20, 30, 45].contains(order.suggestedPrepMinutes)
        ? order.suggestedPrepMinutes.toString()
        : '',
  );
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) {
      int? pendingMins;
      bool isSubmitting = false;

      return StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          Future<void> submitPrepTime(int mins) async {
            if (isSubmitting) return;
            setSheetState(() {
              isSubmitting = true;
              pendingMins = mins;
            });
            try {
              await context
                  .read<OrderQueueProvider>()
                  .confirmOrder(order.id, mins);
              if (!sheetContext.mounted) return;
              Navigator.pop(sheetContext);
              if (popCallerOnSuccess && context.mounted) {
                Navigator.pop(context);
              }
            } catch (error) {
              if (sheetContext.mounted) {
                setSheetState(() {
                  isSubmitting = false;
                  pendingMins = null;
                });
                ScaffoldMessenger.of(sheetContext).showSnackBar(
                  SnackBar(
                    content: Text(
                      userMessage(
                        error,
                        fallback: 'Unable to confirm order. Please try again.',
                      ),
                    ),
                  ),
                );
              }
            }
          }

          return Padding(
            padding: EdgeInsets.only(
                bottom: MediaQuery.of(sheetContext).viewInsets.bottom),
            child: SheetSurface(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 12),
                  Text(
                    'Preparation Time',
                    style: GoogleFonts.inter(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'How long will it take to prepare this order?',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppTheme.muted),
                  ),
                  const SizedBox(height: 20),

                  // Instant Ready Option
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: isSubmitting ? null : () => submitPrepTime(0),
                      borderRadius: BorderRadius.circular(16),
                      child: Ink(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 14),
                        decoration: BoxDecoration(
                          color: !order.requiresPrep
                              ? AppTheme.success.withValues(alpha: 0.12)
                              : AppTheme.surfaceVariant
                                  .withValues(alpha: isSubmitting ? 0.3 : 0.6),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: !order.requiresPrep
                                ? AppTheme.success.withValues(alpha: 0.4)
                                : AppTheme.border.withValues(alpha: 0.5),
                            width: !order.requiresPrep ? 1.5 : 1,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppTheme.success,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.bolt_rounded,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          'Ready Immediately (0 mins)',
                                          style: GoogleFonts.inter(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                            color: AppTheme.text,
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      if (!order.requiresPrep) ...[
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: AppTheme.success,
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: const Text(
                                            'Recommended',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Off-the-shelf, groceries, drinks, or items packed already',
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      color: AppTheme.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (isSubmitting && pendingMins == 0)
                              const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                      AppTheme.success),
                                ),
                              )
                            else
                              const Icon(Icons.arrow_forward_ios_rounded,
                                  size: 14, color: AppTheme.muted),
                          ],
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 20),
                  Row(
                    children: [
                      const Expanded(child: Divider()),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          'OR SET PREP TIME',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                            color: AppTheme.muted,
                          ),
                        ),
                      ),
                      const Expanded(child: Divider()),
                    ],
                  ),
                  const SizedBox(height: 16),

                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    alignment: WrapAlignment.center,
                    children: [5, 10, 15, 20, 30, 45].map((mins) {
                      final isSuggested = order.suggestedPrepMinutes == mins;
                      final isThisPending = isSubmitting && pendingMins == mins;
                      final isOtherPending = isSubmitting && pendingMins != mins;

                      return Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: isSubmitting ? null : () => submitPrepTime(mins),
                          borderRadius: BorderRadius.circular(16),
                          child: Ink(
                            width: 80,
                            height: 80,
                            decoration: BoxDecoration(
                              color: isSuggested
                                  ? AppTheme.primarySoft
                                  : AppTheme.surfaceVariant
                                      .withValues(alpha: isOtherPending ? 0.25 : 0.5),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isSuggested
                                    ? AppTheme.primary
                                    : AppTheme.border.withValues(alpha: 0.5),
                                width: isSuggested ? 1.5 : 1,
                              ),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (isThisPending) ...[
                                  const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                          AppTheme.primary),
                                    ),
                                  ),
                                ] else ...[
                                  Text(
                                    '$mins',
                                    style: GoogleFonts.inter(
                                        fontSize: 24,
                                        fontWeight: FontWeight.w800,
                                        color: isOtherPending
                                            ? AppTheme.muted
                                            : AppTheme.primary),
                                  ),
                                  Text(
                                    'mins',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: isOtherPending
                                            ? AppTheme.muted
                                            : AppTheme.muted,
                                        fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: customCtrl,
                          keyboardType: TextInputType.number,
                          enabled: !isSubmitting,
                          decoration: InputDecoration(
                            hintText: 'Custom mins (0 = Ready now)',
                            filled: true,
                            fillColor: AppTheme.surfaceVariant
                                .withValues(alpha: 0.3),
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 14),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      ElevatedButton(
                        onPressed: isSubmitting
                            ? null
                            : () {
                                final val =
                                    int.tryParse(customCtrl.text.trim());
                                if (val != null && val >= 0) {
                                  submitPrepTime(val);
                                }
                              },
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 24, vertical: 14),
                        ),
                        child: isSubmitting &&
                                pendingMins != null &&
                                pendingMins != 0 &&
                                ![5, 10, 15, 20, 30, 45].contains(pendingMins)
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor:
                                      AlwaysStoppedAnimation<Color>(Colors.white),
                                ),
                              )
                            : const Text('Set'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}
