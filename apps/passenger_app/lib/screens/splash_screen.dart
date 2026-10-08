import 'package:core/app_update/app_update_prompt.dart';
import 'package:core/app_update/app_update_service.dart';
import 'package:core/auth_store.dart';
import 'package:core/config.dart';
import 'package:flutter/material.dart';
import 'package:core/ui_primitives.dart';
import 'package:provider/provider.dart';

class PassengerSplashScreen extends StatefulWidget {
  final AppUpdateService? appUpdateService;
  const PassengerSplashScreen({
    super.key,
    this.appUpdateService,
  });

  @override
  State<PassengerSplashScreen> createState() => _PassengerSplashScreenState();
}

class _PassengerSplashScreenState extends State<PassengerSplashScreen>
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
        _checkAuthAndNavigate();
      }
    });
  }

  Future<void> _checkAuthAndNavigate() async {
    final startedAt = DateTime.now();
    final auth = context.read<AuthStore>();

    if (auth.isLoggedIn) {
      try {
        await auth
            .refreshProfile(baseUrl: CoreConfig.apiBase)
            .timeout(const Duration(seconds: 4));
      } catch (error) {
        debugPrint('Passenger session validation: $error');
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
        appKey: 'passenger',
        service: widget.appUpdateService,
      );
    } catch (error) {
      debugPrint('Passenger splash update check failed: $error');
    }
    if (!mounted || !canContinue) return;
    AppUpdatePrompt.triggerOtaCheck(context);
    final next = auth.isLoggedIn ? '/home' : '/login';
    Navigator.of(context).pushReplacementNamed(next);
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
