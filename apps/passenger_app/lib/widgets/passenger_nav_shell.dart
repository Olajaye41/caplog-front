import 'package:flutter/material.dart';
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
            Expanded(child: child),
          ],
        ),
      );
    }

    return Scaffold(
      body: child,
      bottomNavigationBar: PassengerBottomNav(
        currentIndex: currentIndex,
        isTablet: isTablet,
      ),
    );
  }
}
