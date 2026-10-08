import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:core/theme.dart';

import '../services/passenger_badge_store.dart';
import '../providers/order_state_notifier.dart';

const List<String> _passengerNavRoutes = [
  '/home',
  '/history',
  '/shop',
  '/notifications',
  '/menu',
];

class PassengerBottomNav extends StatelessWidget {
  const PassengerBottomNav({
    super.key,
    required this.currentIndex,
    this.isTablet = false,
  });

  final int currentIndex;
  final bool isTablet;

  @override
  Widget build(BuildContext context) {
    final badgeStore = context.watch<PassengerBadgeStore>();
    final orderNotifier = context.watch<OrderStateNotifier?>();
    final activeOrders = orderNotifier?.activeCount ?? 0;
    final items = _navItems(
      pendingTrips: badgeStore.pendingTrips,
      unreadNotifications: badgeStore.unreadNotifications,
      activeOrders: activeOrders,
    );

    final surfaceColor = Theme.of(context).colorScheme.surface;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        border: Border(
          top: BorderSide(
            color: isDark
                ? AppTheme.darkBorder
                : AppTheme.border.withValues(alpha: 0.4),
            width: 1,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.06),
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: isTablet ? 72 : 62,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: List.generate(items.length, (index) {
                  final item = items[index];
                  final isActive = index == currentIndex;

                  return Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (index == currentIndex) return;
                        HapticFeedback.selectionClick();
                        Navigator.pushReplacementNamed(
                          context,
                          _passengerNavRoutes[index],
                        );
                      },
                      child: _BottomNavItemWidget(
                        item: item,
                        isActive: isActive,
                        isTablet: isTablet,
                      ),
                    ),
                  );
                }),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomNavItemWidget extends StatelessWidget {
  final _NavItem item;
  final bool isActive;
  final bool isTablet;

  const _BottomNavItemWidget({
    required this.item,
    required this.isActive,
    required this.isTablet,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (isActive) ...[
              // Floating elevated circular icon button protruding upward matching video
              Transform.translate(
                offset: const Offset(0, -12),
                child: Container(
                  width: isTablet ? 52 : 44,
                  height: isTablet ? 52 : 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppTheme.primary,
                    boxShadow: [
                      BoxShadow(
                        color: AppTheme.primary.withValues(alpha: 0.38),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      Icon(
                        item.activeIcon,
                        size: isTablet ? 25 : 22,
                        color: Colors.white,
                      ),
                      if (item.badgeCount > 0)
                        Positioned(
                          top: -2,
                          right: -2,
                          child: _BadgeIndicator(
                            count: item.badgeCount,
                            badgeScale: 0.85,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Transform.translate(
                offset: const Offset(0, -8),
                child: Text(
                  item.label,
                  maxLines: 1,
                  style: GoogleFonts.inter(
                    fontSize: isTablet ? 12 : 10.5,
                    fontWeight: FontWeight.w700,
                    color: isDark ? AppTheme.darkText : AppTheme.text,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
            ] else ...[
              // Inactive standard outline icon + muted label
              Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2, bottom: 3),
                    child: Icon(
                      item.icon,
                      size: isTablet ? 24 : 21,
                      color: AppTheme.muted.withValues(alpha: 0.75),
                    ),
                  ),
                  if (item.badgeCount > 0)
                    Positioned(
                      top: -1,
                      right: -8,
                      child: _BadgeIndicator(
                        count: item.badgeCount,
                        badgeScale: 0.85,
                      ),
                    ),
                ],
              ),
              Text(
                item.label,
                maxLines: 1,
                style: GoogleFonts.inter(
                  fontSize: isTablet ? 11.5 : 10,
                  fontWeight: FontWeight.w500,
                  color: AppTheme.muted.withValues(alpha: 0.85),
                  letterSpacing: -0.1,
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _BadgeIndicator extends StatelessWidget {
  final int count;
  final double badgeScale;

  const _BadgeIndicator({
    required this.count,
    this.badgeScale = 1.0,
  });

  @override
  Widget build(BuildContext context) {
    final displayCount = count.clamp(0, 99);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: 4 * badgeScale,
        vertical: 1.5 * badgeScale,
      ),
      decoration: BoxDecoration(
        color: AppTheme.accent,
        borderRadius: BorderRadius.circular(8 * badgeScale),
        border: Border.all(color: Colors.white, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 3,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      constraints: BoxConstraints(
        minWidth: 15 * badgeScale,
        minHeight: 15 * badgeScale,
      ),
      child: Center(
        child: Text(
          displayCount == 99 ? '99+' : displayCount.toString(),
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(
            color: AppTheme.secondary,
            fontWeight: FontWeight.w900,
            fontSize: 8.5 * badgeScale,
          ),
        ),
      ),
    );
  }
}

class PassengerSideNav extends StatelessWidget {
  const PassengerSideNav({
    super.key,
    required this.currentIndex,
    this.extended = false,
  });

  final int currentIndex;
  final bool extended;

  @override
  Widget build(BuildContext context) {
    final badgeStore = context.watch<PassengerBadgeStore>();
    final orderNotifier = context.watch<OrderStateNotifier?>();
    final activeOrders = orderNotifier?.activeCount ?? 0;
    final items = _navItems(
      pendingTrips: badgeStore.pendingTrips,
      unreadNotifications: badgeStore.unreadNotifications,
      activeOrders: activeOrders,
    );

    return Container(
      width: extended ? 260 : 88,
      margin: const EdgeInsets.fromLTRB(16, 16, 0, 16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(AppTheme.rXl),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A0B1F3B),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppTheme.rXl),
        child: NavigationRail(
          selectedIndex: currentIndex,
          onDestinationSelected: (index) {
            if (index == currentIndex) return;
            Navigator.pushReplacementNamed(context, _passengerNavRoutes[index]);
          },
          extended: extended,
          backgroundColor: Colors.white,
          labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
          selectedIconTheme: const IconThemeData(color: AppTheme.primary, size: 24),
          unselectedIconTheme: const IconThemeData(color: AppTheme.muted, size: 22),
          selectedLabelTextStyle: const TextStyle(fontWeight: FontWeight.w700, color: AppTheme.primary),
          unselectedLabelTextStyle: const TextStyle(fontWeight: FontWeight.w600, color: AppTheme.muted),
          destinations: items.map((item) => NavigationRailDestination(
            icon: _NavIconWithBadge(
              icon: item.icon,
              badgeCount: item.badgeCount,
              iconSize: 24,
              badgeScale: 0.9,
              isActive: items.indexOf(item) == currentIndex,
            ),
            selectedIcon: _NavIconWithBadge(
              icon: item.activeIcon,
              badgeCount: item.badgeCount,
              iconSize: 24,
              badgeScale: 0.9,
              isActive: true,
            ),
            label: Text(item.label),
          )).toList(),
        ),
      ),
    );
  }
}

class _NavItem {
  final String label;
  final IconData icon;
  final IconData activeIcon;
  final int badgeCount;
  const _NavItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.badgeCount,
  });
}

List<_NavItem> _navItems({
  required int pendingTrips,
  required int unreadNotifications,
  int activeOrders = 0,
}) {
  return [
    const _NavItem(
      label: 'Home',
      icon: Icons.home_outlined,
      activeIcon: Icons.home_rounded,
      badgeCount: 0,
    ),
    _NavItem(
      label: 'Activity',
      icon: Icons.receipt_long_outlined,
      activeIcon: Icons.receipt_long_rounded,
      badgeCount: pendingTrips,
    ),
    _NavItem(
      label: 'Shop',
      icon: Icons.storefront_outlined,
      activeIcon: Icons.storefront_rounded,
      badgeCount: activeOrders,
    ),
    _NavItem(
      label: 'Inbox',
      icon: Icons.notifications_outlined,
      activeIcon: Icons.notifications_rounded,
      badgeCount: unreadNotifications,
    ),
    const _NavItem(
      label: 'Profile',
      icon: Icons.person_outline_rounded,
      activeIcon: Icons.person_rounded,
      badgeCount: 0,
    ),
  ];
}

class _NavIconWithBadge extends StatelessWidget {
  const _NavIconWithBadge({
    required this.icon,
    required this.badgeCount,
    required this.iconSize,
    this.badgeScale = 1.0,
    this.isActive = false,
  });

  final IconData icon;
  final int badgeCount;
  final double iconSize;
  final double badgeScale;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final count = badgeCount.clamp(0, 99);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          decoration: BoxDecoration(
            color: isActive ? AppTheme.primary.withValues(alpha: 0.08) : Colors.transparent,
            borderRadius: BorderRadius.circular(AppTheme.rSm),
          ),
          child: Icon(
            icon, 
            size: iconSize, 
            color: isActive ? AppTheme.primary : AppTheme.muted.withValues(alpha: 0.6),
          ),
        ),
        if (count > 0)
          Positioned(
            right: 4 * badgeScale,
            top: -2 * badgeScale,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 5 * badgeScale, vertical: 2 * badgeScale),
              decoration: BoxDecoration(
                color: AppTheme.accent,
                borderRadius: BorderRadius.circular(8 * badgeScale),
                border: Border.all(color: Colors.white, width: 1.5),
                boxShadow: [
                  BoxShadow(color: AppTheme.accent.withValues(alpha: 0.3), blurRadius: 4, offset: const Offset(0, 2)),
                ],
              ),
              constraints: BoxConstraints(minWidth: 16 * badgeScale, minHeight: 16 * badgeScale),
              child: Center(
                child: Text(
                  count == 99 ? '99+' : count.toString(),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.secondary, fontWeight: FontWeight.w900, fontSize: 9 * badgeScale),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

