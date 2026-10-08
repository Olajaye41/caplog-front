import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/models/merchant_order.dart';

import '../providers/order_state_notifier.dart';
import 'passenger_bottom_nav.dart';

class PassengerNavShell extends StatelessWidget {
  const PassengerNavShell({
    super.key,
    required this.currentIndex,
    required this.child,
  });

  final int currentIndex;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isDesktop = width >= 1100;
    final isTablet = width >= 720;

    if (isDesktop) {
      final extendRail = width >= 1280;
      return Scaffold(
        body: Row(
          children: [
            PassengerSideNav(
              currentIndex: currentIndex,
              extended: extendRail,
            ),
            Expanded(
              child: Column(
                children: [
                  Expanded(child: child),
                  const _ActiveOrderBar(),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      body: child,
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const _ActiveOrderBar(),
          PassengerBottomNav(
            currentIndex: currentIndex,
            isTablet: isTablet,
          ),
        ],
      ),
    );
  }
}

class _ActiveOrderBar extends StatelessWidget {
  const _ActiveOrderBar();

  String _statusLabel(MerchantOrderStatus status) => switch (status) {
        MerchantOrderStatus.pending => 'Order placed',
        MerchantOrderStatus.confirmed => 'Order confirmed',
        MerchantOrderStatus.preparing => 'Being prepared',
        MerchantOrderStatus.readyForPickup => 'Ready for pickup',
        MerchantOrderStatus.pickedUp => 'On the way to you',
        MerchantOrderStatus.delivered => 'Delivered',
        MerchantOrderStatus.cancelled => 'Cancelled',
        MerchantOrderStatus.declined => 'Declined',
      };

  @override
  Widget build(BuildContext context) {
    final orderNotifier = context.watch<OrderStateNotifier?>();
    final activeOrders = orderNotifier?.activeOrders ?? [];
    if (activeOrders.isEmpty) return const SizedBox.shrink();

    final order = activeOrders.first;
    final statusText = _statusLabel(order.status);

    final surfaceColor = Theme.of(context).colorScheme.surface;

    return Semantics(
      button: true,
      label: 'Active order from ${order.merchantName}. Status: $statusText. Tap to view live tracking.',
      child: Material(
        color: surfaceColor,
        child: InkWell(
          onTap: () {
            final currentRoute = ModalRoute.of(context)?.settings;
            if (currentRoute?.name == '/order-tracking' &&
                currentRoute?.arguments == order.id) {
              return;
            }
            Navigator.pushNamed(
              context,
              '/order-tracking',
              arguments: order.id,
            );
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: surfaceColor,
              border: Border(
                top: BorderSide(
                  color: AppTheme.border.withValues(alpha: 0.5),
                  width: 1,
                ),
                left: const BorderSide(
                  color: AppTheme.primary,
                  width: 4,
                ),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 10,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: Row(
              children: [
                const PulsingDot(color: AppTheme.primary, size: 10),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        order.merchantName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                          color: AppTheme.text,
                        ),
                      ),
                      Text(
                        statusText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontWeight: FontWeight.w500,
                          fontSize: 11,
                          color: AppTheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (activeOrders.length > 1)
                  Container(
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.primarySoft,
                      borderRadius: BorderRadius.circular(AppTheme.rSm),
                    ),
                    child: Text(
                      '+${activeOrders.length - 1} more',
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.primary,
                      ),
                    ),
                  ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppTheme.primary,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
