import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/theme.dart';
import '../services/merchant_badge_store.dart';

const List<String> _merchantNavRoutes = [
  '/dashboard',
  '/menu',
  '/earnings',
  '/notifications',
  '/settings',
];

class MerchantBottomNav extends StatelessWidget {
  final int currentIndex;
  const MerchantBottomNav({super.key, required this.currentIndex});

  @override
  Widget build(BuildContext context) {
    final badgeStore = context.watch<MerchantBadgeStore>();
    
    return BottomNavigationBar(
      currentIndex: currentIndex,
      onTap: (index) {
        if (index == currentIndex) return;
        Navigator.pushReplacementNamed(context, _merchantNavRoutes[index]);
      },
      type: BottomNavigationBarType.fixed,
      selectedItemColor: AppTheme.primary,
      unselectedItemColor: AppTheme.muted,
      selectedFontSize: 11,
      unselectedFontSize: 11,
      items: [
        BottomNavigationBarItem(
          icon: _IconWithBadge(icon: Icons.dashboard_rounded, badge: badgeStore.pendingOrders),
          label: 'Home',
        ),
        const BottomNavigationBarItem(icon: Icon(Icons.restaurant_menu), label: 'Menu'),
        const BottomNavigationBarItem(icon: Icon(Icons.payments), label: 'Earnings'),
        BottomNavigationBarItem(
          icon: _IconWithBadge(icon: Icons.notifications, badge: badgeStore.unreadNotifications),
          label: 'Notifications',
        ),
        const BottomNavigationBarItem(icon: Icon(Icons.settings), label: 'Settings'),
      ],
    );
  }
}

class _IconWithBadge extends StatelessWidget {
  final IconData icon;
  final int badge;
  const _IconWithBadge({required this.icon, required this.badge});

  @override
  Widget build(BuildContext context) {
    if (badge == 0) return Icon(icon);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(icon),
        Positioned(
          right: -8,
          top: -8,
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
            constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
            child: Text(
              '$badge',
              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ],
    );
  }
}
