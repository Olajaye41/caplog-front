import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:core/theme.dart';

class PassengerOnboardingScreen extends StatefulWidget {
  const PassengerOnboardingScreen({super.key});

  @override
  State<PassengerOnboardingScreen> createState() =>
      _PassengerOnboardingScreenState();
}

class _PassengerOnboardingScreenState extends State<PassengerOnboardingScreen>
    with TickerProviderStateMixin {
  final _pageCtrl = PageController();
  late final AnimationController _floatCtrl;
  late final Animation<double> _floatAnim;
  int _current = 0;

  static const _slides = [
    _OnboardingSlide(
      gradientColors: [Color(0xFF036D28), Color(0xFF048A33), Color(0xFF05A83F)],
      icon: Icons.local_shipping_rounded,
      decorIcon: Icons.route_rounded,
      badge: '⚡ Fast & Reliable',
      title: 'Deliveries\n& Shopping',
      subtitle: 'One app for everything — send packages, request deliveries, and shop from local merchants near you.',
    ),
    _OnboardingSlide(
      gradientColors: [Color(0xFF0D47A1), Color(0xFF1565C0), Color(0xFF1976D2)],
      icon: Icons.storefront_rounded,
      decorIcon: Icons.shopping_bag_rounded,
      badge: '🛍️ Local Marketplace',
      title: 'Discover\nLocal Merchants',
      subtitle: 'Browse food, groceries, electronics & fashion from verified stores delivered straight to your door.',
    ),
    _OnboardingSlide(
      gradientColors: [Color(0xFF6A1B9A), Color(0xFF7B1FA2), Color(0xFF8E24AA)],
      icon: Icons.location_on_rounded,
      decorIcon: Icons.shield_rounded,
      badge: '🛡️ Safe & Transparent',
      title: 'Track Every\nDelivery & Order',
      subtitle: 'Real-time GPS tracking, live driver updates, and complete order history — always in control.',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _floatCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat(reverse: true);
    _floatAnim = Tween<double>(begin: -8, end: 8).animate(
      CurvedAnimation(parent: _floatCtrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    _floatCtrl.dispose();
    super.dispose();
  }

  void _next() {
    if (_current < _slides.length - 1) {
      _pageCtrl.nextPage(
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
      );
    } else {
      Navigator.pushReplacementNamed(context, '/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // Full-bleed slide backgrounds
          PageView.builder(
            controller: _pageCtrl,
            onPageChanged: (i) => setState(() => _current = i),
            itemCount: _slides.length,
            itemBuilder: (context, i) => _SlideBackground(
              slide: _slides[i],
              floatAnim: _floatAnim,
            ),
          ),

          // Bottom content panel
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _BottomPanel(
              slide: _slides[_current],
              current: _current,
              total: _slides.length,
              onNext: _next,
              onSkip: () =>
                  Navigator.pushReplacementNamed(context, '/login'),
            ),
          ),
        ],
      ),
    );
  }
}

class _OnboardingSlide {
  const _OnboardingSlide({
    required this.gradientColors,
    required this.icon,
    required this.decorIcon,
    required this.badge,
    required this.title,
    required this.subtitle,
  });
  final List<Color> gradientColors;
  final IconData icon;
  final IconData decorIcon;
  final String badge;
  final String title;
  final String subtitle;
}

class _SlideBackground extends StatelessWidget {
  const _SlideBackground({required this.slide, required this.floatAnim});
  final _OnboardingSlide slide;
  final Animation<double> floatAnim;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: slide.gradientColors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: [
          // Decorative circles
          Positioned(
            right: -60,
            top: -60,
            child: Container(
              width: 280,
              height: 280,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.06),
              ),
            ),
          ),
          Positioned(
            left: -40,
            bottom: 200,
            child: Container(
              width: 180,
              height: 180,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.05),
              ),
            ),
          ),
          Positioned(
            right: 60,
            bottom: 160,
            child: Container(
              width: 100,
              height: 100,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.08),
              ),
            ),
          ),
          // Floating illustration icon
          Positioned(
            top: MediaQuery.sizeOf(context).height * 0.14,
            left: 0,
            right: 0,
            child: AnimatedBuilder(
              animation: floatAnim,
              builder: (context, child) => Transform.translate(
                offset: Offset(0, floatAnim.value),
                child: child,
              ),
              child: Center(
                child: Container(
                  width: 180,
                  height: 180,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    slide.icon,
                    size: 90,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
          // Decor icon (subtle top-right)
          Positioned(
            top: 60,
            right: 24,
            child: Icon(
              slide.decorIcon,
              size: 36,
              color: Colors.white.withValues(alpha: 0.18),
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomPanel extends StatelessWidget {
  const _BottomPanel({
    required this.slide,
    required this.current,
    required this.total,
    required this.onNext,
    required this.onSkip,
  });
  final _OnboardingSlide slide;
  final int current;
  final int total;
  final VoidCallback onNext;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final isLast = current == total - 1;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      padding: const EdgeInsets.fromLTRB(28, 28, 28, 0),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Badge pill
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppTheme.primarySoft,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                slide.badge,
                style: GoogleFonts.inter(
                  color: AppTheme.primary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 14),
            // Title
            Text(
              slide.title,
              style: GoogleFonts.inter(
                fontSize: 30,
                fontWeight: FontWeight.w800,
                color: AppTheme.text,
                letterSpacing: -1,
                height: 1.15,
              ),
            ),
            const SizedBox(height: 12),
            // Subtitle
            Text(
              slide.subtitle,
              style: GoogleFonts.inter(
                fontSize: 15,
                color: AppTheme.muted,
                height: 1.55,
                fontWeight: FontWeight.w400,
              ),
            ),
            const SizedBox(height: 28),
            // Indicators + CTA row
            Row(
              children: [
                // Dot indicators
                Row(
                  children: List.generate(total, (i) {
                    final active = i == current;
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOutCubic,
                      margin: const EdgeInsets.only(right: 6),
                      width: active ? 24 : 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: active
                            ? AppTheme.primary
                            : AppTheme.border,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    );
                  }),
                ),
                const Spacer(),
                // Skip button
                if (!isLast)
                  TextButton(
                    onPressed: onSkip,
                    style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4)),
                    child: Text(
                      'Skip',
                      style: GoogleFonts.inter(
                        color: AppTheme.muted,
                        fontWeight: FontWeight.w500,
                        fontSize: 14,
                      ),
                    ),
                  ),
                const SizedBox(width: 8),
                // Next / Get Started CTA
                GestureDetector(
                  onTap: onNext,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    padding: EdgeInsets.symmetric(
                      horizontal: isLast ? 24 : 20,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF048A33), Color(0xFF05A83F)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [
                        BoxShadow(
                          color: AppTheme.primary.withValues(alpha: 0.4),
                          blurRadius: 14,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          isLast ? 'Get Started' : 'Next',
                          style: GoogleFonts.inter(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          isLast
                              ? Icons.arrow_forward_rounded
                              : Icons.chevron_right_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            // Already have account
            Center(
              child: GestureDetector(
                onTap: onSkip,
                child: RichText(
                  text: TextSpan(
                    text: 'Already have an account? ',
                    style: GoogleFonts.inter(
                      color: AppTheme.muted,
                      fontSize: 13,
                    ),
                    children: [
                      TextSpan(
                        text: 'Sign in',
                        style: GoogleFonts.inter(
                          color: AppTheme.primary,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}
