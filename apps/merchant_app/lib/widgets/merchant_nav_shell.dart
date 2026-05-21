import 'package:flutter/material.dart';
import 'package:core/theme.dart';
import 'merchant_bottom_nav.dart';

class MerchantNavShell extends StatelessWidget {
  final int currentIndex;
  final Widget child;

  const MerchantNavShell({
    super.key,
    required this.currentIndex,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: child,
      bottomNavigationBar: MerchantBottomNav(currentIndex: currentIndex),
    );
  }
}
