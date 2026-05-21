import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/theme.dart';

import '../services/driver_badge_store.dart';

const List<String> _driverNavRoutes = [
  '/dashboard',
  '/history',
  '/wallet',
  '/notifications',
  '/menu',
];

class DriverBottomNav extends StatelessWidget {
  const DriverBottomNav({
    super.key,
    required this.currentIndex,
    this.isTablet = false,
  });

  final int currentIndex;
  final bool isTablet;

  @override
  Widget build(BuildContext context) {
    final badgeStore = context.watch<DriverBadgeStore>();
    final items = _navItems(
      pendingTrips: badgeStore.pendingTrips,
      unreadNotifications: badgeStore.unreadNotifications,
    );
    final iconSize = isTablet ? 26.0 : 22.0;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppTheme.border.withValues(alpha: 0.5), width: 1)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: BottomNavigationBar(
        currentIndex: currentIndex,
        onTap: (index) {
          if (index == currentIndex) return;
          Navigator.pushReplacementNamed(context, _driverNavRoutes[index]);
        },
        backgroundColor: Colors.white,
        elevation: 0,
        selectedItemColor: AppTheme.primary,
        unselectedItemColor: AppTheme.muted.withValues(alpha: 0.6),
        selectedLabelStyle: TextStyle(fontWeight: FontWeight.w800, fontSize: isTablet ? 13 : 11, letterSpacing: 0.2),
        unselectedLabelStyle: TextStyle(fontWeight: FontWeight.w700, fontSize: isTablet ? 12 : 10, letterSpacing: 0.1),
        type: BottomNavigationBarType.fixed,
        items: items.map((item) => BottomNavigationBarItem(
          icon: Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: _NavIconWithBadge(
              icon: item.icon,
              badgeCount: item.badgeCount,
              iconSize: iconSize,
              isActive: items.indexOf(item) == currentIndex,
            ),
          ),
          label: item.label,
        )).toList(),
      ),
    );
  }
}

class DriverSideNav extends StatelessWidget {
  const DriverSideNav({
    super.key,
    required this.currentIndex,
    this.extended = false,
  });

  final int currentIndex;
  final bool extended;

  @override
  Widget build(BuildContext context) {
    final badgeStore = context.watch<DriverBadgeStore>();
    final items = _navItems(
      pendingTrips: badgeStore.pendingTrips,
      unreadNotifications: badgeStore.unreadNotifications,
    );

    return Container(
      width: extended ? 260 : 88,
      margin: const EdgeInsets.fromLTRB(16, 16, 0, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A0B1F3B),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: NavigationRail(
          selectedIndex: currentIndex,
          onDestinationSelected: (index) {
            if (index == currentIndex) return;
            Navigator.pushReplacementNamed(context, _driverNavRoutes[index]);
          },
          extended: extended,
          backgroundColor: Colors.white,
          labelType:
              extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
          selectedIconTheme:
              const IconThemeData(color: AppTheme.primary, size: 24),
          unselectedIconTheme:
              const IconThemeData(color: AppTheme.muted, size: 22),
          selectedLabelTextStyle: const TextStyle(
            fontWeight: FontWeight.w700,
            color: AppTheme.primary,
          ),
          unselectedLabelTextStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            color: AppTheme.muted,
          ),
          destinations: items
              .map(
                (item) => NavigationRailDestination(
                  icon: _NavIconWithBadge(
                    icon: item.icon,
                    badgeCount: item.badgeCount,
                    iconSize: 24,
                    badgeScale: 0.9,
                  ),
                  selectedIcon: _NavIconWithBadge(
                    icon: item.icon,
                    badgeCount: item.badgeCount,
                    iconSize: 24,
                    badgeScale: 0.9,
                  ),
                  label: Text(item.label),
                ),
              )
              .toList(growable: false),
        ),
      ),
    );
  }
}

class _NavItem {
  final String label;
  final IconData icon;
  final int badgeCount;

  const _NavItem({
    required this.label,
    required this.icon,
    required this.badgeCount,
  });
}

List<_NavItem> _navItems({
  required int pendingTrips,
  required int unreadNotifications,
}) {
  return [
    const _NavItem(label: 'Home', icon: Icons.home_outlined, badgeCount: 0),
    _NavItem(
      label: 'History',
      icon: Icons.history,
      badgeCount: pendingTrips,
    ),
    const _NavItem(
      label: 'Wallet',
      icon: Icons.account_balance_wallet_outlined,
      badgeCount: 0,
    ),
    _NavItem(
      label: 'Notifications',
      icon: Icons.notifications_none,
      badgeCount: unreadNotifications,
    ),
    const _NavItem(label: 'Menu', icon: Icons.menu, badgeCount: 0),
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
            borderRadius: BorderRadius.circular(12),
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
              padding: EdgeInsets.symmetric(
                horizontal: 5 * badgeScale,
                vertical: 2 * badgeScale,
              ),
              decoration: BoxDecoration(
                color: AppTheme.accent,
                borderRadius: BorderRadius.circular(8 * badgeScale),
                border: Border.all(color: Colors.white, width: 1.5),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.accent.withValues(alpha: 0.3),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              constraints: BoxConstraints(
                minWidth: 16 * badgeScale,
                minHeight: 16 * badgeScale,
              ),
              child: Center(
                child: Text(
                  count == 99 ? '99+' : count.toString(),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppTheme.primary,
                    fontWeight: FontWeight.w900,
                    fontSize: 9 * badgeScale,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
