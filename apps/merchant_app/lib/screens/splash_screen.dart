import 'package:flutter/material.dart';
import 'package:core/app_update/app_update_prompt.dart';
import 'package:core/auth_store.dart';
import 'package:core/ui_primitives.dart';
import 'package:provider/provider.dart';
import 'package:core/config.dart';

class MerchantSplashScreen extends StatefulWidget {
  const MerchantSplashScreen({super.key});

  @override
  State<MerchantSplashScreen> createState() => _MerchantSplashScreenState();
}

class _MerchantSplashScreenState extends State<MerchantSplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 900));
    _scale = Tween<double>(begin: 0.9, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
    );
    _fade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeIn),
    );
    _controller.forward();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _checkAuth();
      }
    });
  }

  Future<void> _checkAuth() async {
    final startedAt = DateTime.now();
    final auth = context.read<AuthStore>();

    // Attempt to refresh profile to get latest merchant status
    if (auth.isLoggedIn) {
      try {
        await auth
            .refreshProfile(baseUrl: CoreConfig.apiBase)
            .timeout(const Duration(seconds: 5));
      } catch (e) {
        debugPrint('Profile refresh failed: $e');
      }
    }

    if (!mounted) return;

    final elapsed = DateTime.now().difference(startedAt);
    const minimumSplashDuration = Duration(milliseconds: 1400);
    if (elapsed < minimumSplashDuration) {
      await Future.delayed(minimumSplashDuration - elapsed);
    }

    if (!mounted) return;

    var canContinue = true;
    try {
      canContinue = await AppUpdatePrompt.maybeShow(
        context,
        appKey: 'merchant',
      );
    } catch (error) {
      debugPrint('Merchant splash update check failed: $error');
    }
    if (!mounted || !canContinue) return;
    AppUpdatePrompt.triggerOtaCheck(context);

    if (auth.isLoggedIn) {
      final user = auth.user;
      final merchant = user?['merchant'];
      if (merchant != null && merchant['approval_status'] == 'approved') {
        Navigator.pushReplacementNamed(context, '/dashboard');
      } else if (merchant != null && merchant['approval_status'] == 'pending') {
        Navigator.pushReplacementNamed(context, '/onboarding/review');
      } else {
        Navigator.pushReplacementNamed(context, '/onboarding/profile');
      }
    } else {
      Navigator.pushReplacementNamed(context, '/login');
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final logoWidth = screenWidth >= 1200
        ? 320.0
        : screenWidth >= 900
            ? 280.0
            : screenWidth >= 600
                ? 220.0
                : 180.0;

    return ResponsiveScaffold(
      backgroundColor: Colors.white,
      body: Center(
        child: FadeTransition(
          opacity: _fade,
          child: ScaleTransition(
            scale: _scale,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Image.asset(
                'Caplog-Logo-V1.png',
                width: logoWidth,
                fit: BoxFit.contain,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
