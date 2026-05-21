import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'theme.dart';

// ─── Sheet Handle ────────────────────────────────────────────────
class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 40,
        height: 4,
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: AppTheme.border,
          borderRadius: BorderRadius.circular(99),
        ),
      ),
    );
  }
}

// ─── Sheet Surface ───────────────────────────────────────────────
class SheetSurface extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool showHandle;
  const SheetSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(20, 8, 20, 20),
    this.showHandle = true,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius:
            const BorderRadius.vertical(top: Radius.circular(AppTheme.rXl)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x18000000),
            blurRadius: 40,
            offset: Offset(0, -8),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: padding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showHandle) const SheetHandle(),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Surface Card (with press animation) ─────────────────────────
class SurfaceCard extends StatefulWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final Color? color;
  final double? radius;
  final VoidCallback? onTap;
  const SurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.color,
    this.radius,
    this.onTap,
  });

  @override
  State<SurfaceCard> createState() => _SurfaceCardState();
}

class _SurfaceCardState extends State<SurfaceCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 120),
      reverseDuration: const Duration(milliseconds: 200),
    );
    _scale = Tween<double>(begin: 1.0, end: 0.975).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final card = AnimatedBuilder(
      animation: _scale,
      builder: (context, child) => Transform.scale(
        scale: _scale.value,
        child: child,
      ),
      child: Container(
        margin: widget.margin,
        padding: widget.padding,
        decoration: BoxDecoration(
          color: widget.color ?? AppTheme.surface,
          borderRadius:
              BorderRadius.circular(widget.radius ?? AppTheme.rLg),
          border: Border.all(color: AppTheme.borderLight, width: 1),
          boxShadow: AppTheme.shadowMd,
        ),
        child: widget.child,
      ),
    );

    if (widget.onTap == null) return card;
    return GestureDetector(
      onTapDown: (_) => _ctrl.forward(),
      onTapUp: (_) {
        _ctrl.reverse();
        widget.onTap?.call();
      },
      onTapCancel: () => _ctrl.reverse(),
      child: card,
    );
  }
}



// ─── Status Pill ─────────────────────────────────────────────────
class StatusPill extends StatelessWidget {
  final String label;
  final Color? background;
  final Color? foreground;
  const StatusPill({
    super.key,
    required this.label,
    this.background,
    this.foreground,
  });

  @override
  Widget build(BuildContext context) {
    final bg = background ?? AppTheme.primarySoft;
    final fg = foreground ?? AppTheme.primaryDark;
    return AnimatedContainer(
      duration: AppTheme.durationMedium,
      curve: AppTheme.curveSmooth,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          color: fg,
          fontWeight: FontWeight.w700,
          fontSize: 12,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

// ─── Pulsing Dot (online/live indicator) ─────────────────────────
class PulsingDot extends StatefulWidget {
  final Color color;
  final double size;
  const PulsingDot({
    super.key,
    this.color = AppTheme.success,
    this.size = 10,
  });

  @override
  State<PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        final pulse = 1.0 + (_ctrl.value * 0.4);
        return Container(
          width: widget.size * pulse,
          height: widget.size * pulse,
          decoration: BoxDecoration(
            color: widget.color
                .withValues(alpha: 0.3 + (_ctrl.value * 0.7)),
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: widget.color.withValues(alpha: 0.3),
                blurRadius: widget.size * pulse,
              ),
            ],
          ),
        );
      },
    );
  }
}

// ─── Animated Counter ────────────────────────────────────────────
class AnimatedCounter extends StatelessWidget {
  final double value;
  final String prefix;
  final String suffix;
  final TextStyle? style;
  final int decimals;
  final Duration duration;

  const AnimatedCounter({
    super.key,
    required this.value,
    this.prefix = '',
    this.suffix = '',
    this.style,
    this.decimals = 0,
    this.duration = const Duration(milliseconds: 800),
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value),
      duration: duration,
      curve: AppTheme.curveSmooth,
      builder: (context, v, _) {
        final formatted = decimals > 0
            ? v.toStringAsFixed(decimals)
            : v.toInt().toString();
        return Text(
          '$prefix$formatted$suffix',
          style: style ??
              GoogleFonts.inter(
                fontWeight: FontWeight.w700,
                fontSize: 22,
              ),
        );
      },
    );
  }
}

// ─── Shimmer Loader ──────────────────────────────────────────────
class ShimmerLoader extends StatefulWidget {
  final double width;
  final double height;
  final double radius;
  const ShimmerLoader({
    super.key,
    this.width = double.infinity,
    this.height = 16,
    this.radius = 8,
  });

  @override
  State<ShimmerLoader> createState() => _ShimmerLoaderState();
}

class _ShimmerLoaderState extends State<ShimmerLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            gradient: LinearGradient(
              begin: Alignment(-1.0 + (_ctrl.value * 3), 0),
              end: Alignment(-0.5 + (_ctrl.value * 3), 0),
              colors: [
                AppTheme.border,
                AppTheme.bg,
                AppTheme.border,
              ],
            ),
          ),
        );
      },
    );
  }
}

// ─── Slide-Up Transition (staggered list items) ──────────────────
class SlideUpItem extends StatelessWidget {
  final Widget child;
  final int index;
  final Duration delay;
  final Duration duration;

  const SlideUpItem({
    super.key,
    required this.child,
    this.index = 0,
    this.delay = const Duration(milliseconds: 60),
    this.duration = const Duration(milliseconds: 400),
  });

  @override
  Widget build(BuildContext context) {
    final totalDelay = Duration(
      milliseconds: delay.inMilliseconds * index,
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: duration + totalDelay,
      curve: AppTheme.curveSmooth,
      builder: (context, v, child) {
        final progress = totalDelay.inMilliseconds > 0
            ? ((v * (duration + totalDelay).inMilliseconds -
                        totalDelay.inMilliseconds) /
                    duration.inMilliseconds)
                .clamp(0.0, 1.0)
            : v;
        return Transform.translate(
          offset: Offset(0, 24 * (1 - progress)),
          child: Opacity(
            opacity: progress,
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

// ─── Bounce-In Widget ────────────────────────────────────────────
class BounceIn extends StatelessWidget {
  final Widget child;
  final Duration duration;
  final Duration delay;

  const BounceIn({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 600),
    this.delay = Duration.zero,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: duration + delay,
      curve: Curves.elasticOut,
      builder: (context, v, child) {
        final progress = delay.inMilliseconds > 0
            ? ((v * (duration + delay).inMilliseconds -
                        delay.inMilliseconds) /
                    duration.inMilliseconds)
                .clamp(0.0, 1.0)
            : v;
        return Transform.scale(
          scale: progress,
          child: Opacity(
            opacity: progress.clamp(0.0, 1.0),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

// ─── Icon Pill Button ────────────────────────────────────────────
class IconPillButton extends StatelessWidget {
  final IconData icon;
  final String? label;
  final VoidCallback onTap;
  const IconPillButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.label,
  });

  @override
  Widget build(BuildContext context) {
    final hasLabel = label != null && label!.trim().isNotEmpty;
    return Material(
      color: AppTheme.surface,
      elevation: 0,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        splashColor: AppTheme.primary.withValues(alpha: 0.08),
        highlightColor: AppTheme.primary.withValues(alpha: 0.04),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: hasLabel ? 16 : 12,
            vertical: 12,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: AppTheme.borderLight),
            boxShadow: AppTheme.shadowSm,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: AppTheme.primary),
              if (hasLabel) ...[
                const SizedBox(width: 8),
                Text(
                  label!,
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w600,
                    color: AppTheme.text,
                    fontSize: 14,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Section ─────────────────────────────────────────────────────
class Section extends StatelessWidget {
  final String title;
  final Widget child;
  final EdgeInsetsGeometry? padding;
  const Section({
    super.key,
    required this.title,
    required this.child,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
          child: Text(
            title,
            style: GoogleFonts.inter(
              fontWeight: FontWeight.w700,
              fontSize: 16,
              letterSpacing: -0.2,
            ),
          ),
        ),
        SurfaceCard(
          padding: padding ?? const EdgeInsets.all(16),
          child: child,
        ),
      ],
    );
  }
}

// ─── Stat Tile ───────────────────────────────────────────────────
class StatTile extends StatelessWidget {
  final String label, value;
  final IconData? icon;
  final Color? color;
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppTheme.primary;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        boxShadow: AppTheme.shadowSm,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              if (icon != null)
                Container(
                  decoration: BoxDecoration(
                    color: c.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.all(10),
                  child: Icon(icon, color: c, size: 20),
                ),
              const SizedBox(width: 12),
              Text(
                label,
                style: GoogleFonts.inter(
                  color: AppTheme.muted,
                  fontSize: 14,
                ),
              ),
            ],
          ),
          Text(
            value,
            style: GoogleFonts.inter(
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Two-Column Layout ───────────────────────────────────────────
class TwoCol extends StatelessWidget {
  final List<Widget> children;
  const TwoCol({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (_, constraints) => Wrap(
        runSpacing: 12,
        spacing: 12,
        children: children
            .map(
              (w) => SizedBox(
                width: (constraints.maxWidth - 12) / 2,
                child: w,
              ),
            )
            .toList(),
      ),
    );
  }
}

// ─── Labeled Value ───────────────────────────────────────────────
class LabeledValue extends StatelessWidget {
  final String label;
  final String value;
  const LabeledValue({
    super.key,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            color: AppTheme.muted,
            fontSize: 14,
          ),
        ),
        Text(
          value,
          style: GoogleFonts.inter(
            fontWeight: FontWeight.w700,
            fontSize: 14,
          ),
        ),
      ],
    );
  }
}

// ─── Premium Header ──────────────────────────────────────────────
class PremiumHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget>? actions;
  final Widget? bottom;
  final VoidCallback? onBack;

  const PremiumHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions,
    this.bottom,
    this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF048A33), Color(0xFFBBD32B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
        boxShadow: [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 20,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(32)),
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: FractionalTranslation(
                      translation: const Offset(0, 0.65),
                      child: Image.asset(
                        'assets/images/Brand-pattern2-16x9.png',
                        package: 'core',
                        fit: BoxFit.fitWidth,
                        alignment: Alignment.topCenter,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            child: SafeArea(
              bottom: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (onBack != null)
                        IconButton(
                          onPressed: () {
                            if (Navigator.of(context).canPop()) {
                              onBack?.call();
                            }
                          },
                          icon: const Icon(Icons.arrow_back_ios_new, size: 20, color: Colors.white),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                        ),
                      if (onBack != null) const SizedBox(width: 16),
                      Expanded(
                        child: Text(
                          title,
                          style: GoogleFonts.inter(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                          ),
                        ),
                      ),
                      if (actions != null) ...actions!,
                    ],
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      subtitle!,
                      style: GoogleFonts.inter(
                        color: Colors.white.withValues(alpha: 0.8),
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                  if (bottom != null) ...[
                    const SizedBox(height: 20),
                    bottom!,
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Gradient Card ───────────────────────────────────────────────
class GradientCard extends StatelessWidget {
  final Widget child;
  final List<Color>? colors;
  final EdgeInsetsGeometry padding;
  final double? radius;
  final VoidCallback? onTap;

  const GradientCard({
    super.key,
    required this.child,
    this.colors,
    this.padding = const EdgeInsets.all(20),
    this.radius,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final decoration = BoxDecoration(
      gradient: LinearGradient(
        colors: colors ?? [AppTheme.primary, AppTheme.primaryDark],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(radius ?? AppTheme.rLg),
      boxShadow: AppTheme.shadowMd,
    );

    final content = Container(
      padding: padding,
      decoration: decoration,
      child: child,
    );

    if (onTap == null) return content;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(radius ?? AppTheme.rLg),
      child: content,
    );
  }
}

// ─── Responsive Breakpoints ──────────────────────────────────────
class ResponsiveBreakpoints {
  static const double tablet = 720;
  static const double desktop = 1100;
  static const double wide = 1280;
}

// ─── Responsive Frame ────────────────────────────────────────────
class ResponsiveFrame extends StatelessWidget {
  final Widget child;
  final bool fullBleed;
  final double tabletMaxWidth;
  final double desktopMaxWidth;
  final EdgeInsetsGeometry? padding;

  const ResponsiveFrame({
    super.key,
    required this.child,
    this.fullBleed = false,
    this.tabletMaxWidth = 900,
    this.desktopMaxWidth = 1100,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    if (fullBleed) return child;
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= ResponsiveBreakpoints.desktop;
    final isTablet = width >= ResponsiveBreakpoints.tablet;
    final maxWidth = isDesktop
        ? desktopMaxWidth
        : isTablet
            ? tabletMaxWidth
            : double.infinity;
    final inset = padding ??
        EdgeInsets.symmetric(horizontal: isDesktop ? 32 : (isTablet ? 24 : 0));

    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: inset,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: child,
        ),
      ),
    );
  }
}

// ─── Responsive Scaffold ─────────────────────────────────────────
class ResponsiveScaffold extends StatelessWidget {
  final PreferredSizeWidget? appBar;
  final Widget? body;
  final Widget? bottomNavigationBar;
  final FloatingActionButton? floatingActionButton;
  final FloatingActionButtonLocation? floatingActionButtonLocation;
  final Widget? drawer;
  final Widget? endDrawer;
  final Color? backgroundColor;
  final bool extendBody;
  final bool extendBodyBehindAppBar;
  final bool? resizeToAvoidBottomInset;
  final bool fullBleed;

  const ResponsiveScaffold({
    super.key,
    this.appBar,
    this.body,
    this.bottomNavigationBar,
    this.floatingActionButton,
    this.floatingActionButtonLocation,
    this.drawer,
    this.endDrawer,
    this.backgroundColor,
    this.extendBody = false,
    this.extendBodyBehindAppBar = false,
    this.resizeToAvoidBottomInset,
    this.fullBleed = false,
  });

  @override
  Widget build(BuildContext context) {
    final wrappedBody = body == null
        ? null
        : ResponsiveFrame(fullBleed: fullBleed, child: body!);

    return Scaffold(
      appBar: appBar,
      body: wrappedBody,
      bottomNavigationBar: bottomNavigationBar,
      floatingActionButton: floatingActionButton,
      floatingActionButtonLocation: floatingActionButtonLocation,
      drawer: drawer,
      endDrawer: endDrawer,
      backgroundColor: backgroundColor,
      extendBody: extendBody,
      extendBodyBehindAppBar: extendBodyBehindAppBar,
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
    );
  }
}

