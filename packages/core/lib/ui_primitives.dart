import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
          borderRadius: BorderRadius.circular(widget.radius ?? AppTheme.rLg),
          border: Border.all(color: AppTheme.border, width: 1),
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

// ─── Network Error Notice ──────────────────────────────────────
class NetworkErrorNotice extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  final bool stale;

  /// When set, this notice is rendered as a "you're signed out" state
  /// instead of a network error: a lock icon and a "Sign in" action in
  /// place of the wifi-off icon and "Retry" (retrying a request that's
  /// failing for lack of a session just repeats the same failure).
  final VoidCallback? onSignIn;

  const NetworkErrorNotice({
    super.key,
    required this.message,
    required this.onRetry,
    this.stale = false,
    this.onSignIn,
  });

  @override
  Widget build(BuildContext context) {
    final signedOut = onSignIn != null;
    return SurfaceCard(
      color: AppTheme.error.withValues(alpha: 0.06),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(signedOut ? Icons.lock_outline_rounded : Icons.wifi_off_rounded,
              color: AppTheme.error, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  stale
                      ? "Couldn't refresh. Showing previously loaded information."
                      : message,
                  style: const TextStyle(fontSize: 13, height: 1.4),
                ),
                const SizedBox(height: 4),
                Semantics(
                  button: true,
                  label: signedOut ? 'Sign in' : 'Retry',
                  onTap: signedOut ? onSignIn : onRetry,
                  child: ExcludeSemantics(
                    child: TextButton.icon(
                      onPressed: signedOut ? onSignIn : onRetry,
                      icon: Icon(signedOut
                          ? Icons.login_rounded
                          : Icons.refresh_rounded),
                      label: Text(signedOut ? 'Sign in' : 'Retry'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Status Pill ─────────────────────────────────────────────────
class StatusPill extends StatelessWidget {
  final String label;
  final Color? background;
  final Color? foreground;
  final String? semanticLabel;
  const StatusPill({
    super.key,
    required this.label,
    this.background,
    this.foreground,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final bg = background ?? AppTheme.primarySoft;
    final fg = foreground ?? AppTheme.primaryDark;
    return Semantics(
      label: semanticLabel ?? 'Status: $label',
      container: true,
      child: AnimatedContainer(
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
      ),
    );
  }
}

// ─── Pulsing Dot (online/live indicator) ─────────────────────────
class PulsingDot extends StatefulWidget {
  final Color color;
  final double size;
  final String? semanticLabel;
  const PulsingDot({
    super.key,
    this.color = AppTheme.success,
    this.size = 10,
    this.semanticLabel,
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
    return Semantics(
      label: widget.semanticLabel ?? 'Live status active',
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, child) {
          final pulse = 1.0 + (_ctrl.value * 0.4);
          return Container(
            width: widget.size * pulse,
            height: widget.size * pulse,
            decoration: BoxDecoration(
              color: widget.color.withValues(alpha: 0.3 + (_ctrl.value * 0.7)),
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
      ),
    );
  }
}

// ─── Map Marker Pin (accessibility-enabled live map marker) ──────
class MapMarkerPin extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final String? semanticLabel;

  const MapMarkerPin({
    super.key,
    required this.label,
    this.icon = Icons.location_on_rounded,
    this.color = AppTheme.primary,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabel ?? 'Map location: $label',
      container: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: AppTheme.shadowMd,
          border: Border.all(color: color, width: 1.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 16),
            const SizedBox(width: 4),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppTheme.text,
              ),
            ),
          ],
        ),
      ),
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
        final formatted =
            decimals > 0 ? v.toStringAsFixed(decimals) : v.toInt().toString();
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
            ? ((v * (duration + delay).inMilliseconds - delay.inMilliseconds) /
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
            border: Border.all(color: AppTheme.border),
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
        // AppTheme.gradientGreen (not the former primary->accent lime
        // ramp): white title, subtitle, icons and bottom-slot content
        // are placed at every point along this surface, and the lime
        // end of the old gradient fell to 1.68:1 for white text.
        gradient: AppTheme.gradientGreen,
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
              borderRadius:
                  const BorderRadius.vertical(bottom: Radius.circular(32)),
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
                          icon: const Icon(Icons.arrow_back_ios_new,
                              size: 20, color: Colors.white),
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
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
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

// ─── Section Header ──────────────────────────────────────────────
/// Title row with optional "See all" trailing action (ShopFlow pattern).
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.onSeeAll,
    this.seeAllLabel = 'See all',
    this.padding = const EdgeInsets.symmetric(horizontal: 20),
  });

  final String title;
  final String? subtitle;
  final VoidCallback? onSeeAll;
  final String seeAllLabel;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                    color: AppTheme.text,
                    letterSpacing: -0.3,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: AppTheme.muted,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onSeeAll != null)
            GestureDetector(
              onTap: onSeeAll,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: AppTheme.primarySoft,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      seeAllLabel,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.primary,
                      ),
                    ),
                    const SizedBox(width: 2),
                    const Icon(Icons.arrow_forward_rounded,
                        size: 13, color: AppTheme.primary),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ─── Promo Slider Widget ─────────────────────────────────────────
/// Auto-cycling promotional banner carousel with single-card framing and an inward bottom notch where pagination dots rest.
class PromoSliderWidget extends StatefulWidget {
  const PromoSliderWidget({
    super.key,
    required this.slides,
    this.height = 175,
    this.autoPlayInterval = const Duration(seconds: 4),
  });

  final List<PromoSlide> slides;
  final double height;
  final Duration autoPlayInterval;

  @override
  State<PromoSliderWidget> createState() => _PromoSliderWidgetState();
}

class PromoSlide {
  const PromoSlide({
    required this.gradient,
    required this.title,
    required this.subtitle,
    this.badgeText,
    this.buttonText = 'Shop Now',
    this.tagline,
    this.imageUrl,
    this.onTap,
    this.icon,
  });

  final List<Color> gradient;
  final String title;
  final String subtitle;
  final String? badgeText;
  final String? buttonText;
  final String? tagline;
  final String? imageUrl;
  final VoidCallback? onTap;
  final IconData? icon;
}

class _PromoSliderWidgetState extends State<PromoSliderWidget> {
  late final PageController _pageCtrl;
  int _current = 0;
  Timer? _timer;
  static const _clipper = NotchedCardClipper(
    cornerRadius: 18.0,
    notchBaseHalfWidth: 46.0,
    notchTopHalfWidth: 22.0,
    notchDepth: 22.0,
  );

  @override
  void initState() {
    super.initState();
    _pageCtrl = PageController(viewportFraction: 1.0);
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    if (widget.slides.length <= 1) return;
    _timer = Timer.periodic(widget.autoPlayInterval, (_) {
      if (!mounted || !_pageCtrl.hasClients) return;
      final next = (_current + 1) % widget.slides.length;
      _pageCtrl.animateToPage(
        next,
        duration: const Duration(milliseconds: 550),
        curve: Curves.easeInOutCubic,
      );
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pageCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.slides.isEmpty) return const SizedBox.shrink();

    final activeGradient =
        widget.slides[_current.clamp(0, widget.slides.length - 1)].gradient;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: SizedBox(
        height: widget.height,
        child: Stack(
          alignment: Alignment.bottomCenter,
          children: [
            // Outer Frame with Shadow, Rounded Corners, and Bottom-Center Notch
            Positioned.fill(
              child: CustomPaint(
                painter: _NotchedCardShadowPainter(
                  clipper: _clipper,
                  shadowColor: activeGradient.first.withValues(alpha: 0.28),
                  elevation: 8,
                ),
                child: ClipPath(
                  clipper: _clipper,
                  child: PageView.builder(
                    controller: _pageCtrl,
                    onPageChanged: (i) {
                      setState(() => _current = i);
                      _startTimer(); // Reset auto-play on manual interaction
                    },
                    itemCount: widget.slides.length,
                    itemBuilder: (context, i) {
                      final slide = widget.slides[i];
                      // Straight-corner card sliding inside the clipped frame
                      return _PromoCard(slide: slide);
                    },
                  ),
                ),
              ),
            ),

            // Pagination dots seated directly inside the frame's bottom curved notch
            Positioned(
              bottom: 5.5,
              child: Container(
                height: 12,
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(widget.slides.length, (i) {
                    final active = i == _current;
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOutCubic,
                      margin: const EdgeInsets.symmetric(horizontal: 2.5),
                      width: active ? 18 : 5.5,
                      height: 5.5,
                      decoration: BoxDecoration(
                        color: active ? AppTheme.primary : const Color(0xFFC4CBD4),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    );
                  }),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Custom clipper that adds a smooth rounded concave notch at the bottom center of the frame
/// creating the signature housing for the pagination dots matching the reference video.
class NotchedCardClipper extends CustomClipper<Path> {
  final double cornerRadius;
  final double notchBaseHalfWidth;
  final double notchTopHalfWidth;
  final double notchDepth;

  const NotchedCardClipper({
    this.cornerRadius = 18.0,
    this.notchBaseHalfWidth = 46.0,
    this.notchTopHalfWidth = 22.0,
    this.notchDepth = 22.0,
  });

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    final r = cornerRadius;
    final cx = w / 2;
    final baseHalfW = notchBaseHalfWidth;
    final topHalfW = notchTopHalfWidth;
    final depth = notchDepth;

    final path = Path();
    // Top-left corner
    path.moveTo(0, r);
    path.quadraticBezierTo(0, 0, r, 0);

    // Top edge
    path.lineTo(w - r, 0);

    // Top-right corner
    path.quadraticBezierTo(w, 0, w, r);

    // Right edge
    path.lineTo(w, h - r);

    // Bottom-right corner
    path.quadraticBezierTo(w, h, w - r, h);

    // Right flat bottom edge to notch base start
    final rightBaseX = cx + baseHalfW;
    final rightTopX = cx + topHalfW;
    final leftTopX = cx - topHalfW;
    final leftBaseX = cx - baseHalfW;

    path.lineTo(rightBaseX, h);

    // Right side of notch (Smooth rounded S-curve curving upward-inward to the top shoulder)
    path.cubicTo(
      rightBaseX - 14.0,
      h,
      rightTopX + 11.0,
      h - depth,
      rightTopX,
      h - depth,
    );

    // Flat horizontal top ceiling of the notch
    path.lineTo(leftTopX, h - depth);

    // Left side of notch (Smooth rounded S-curve curving downward-outward to the base flare)
    path.cubicTo(
      leftTopX - 11.0,
      h - depth,
      leftBaseX + 14.0,
      h,
      leftBaseX,
      h,
    );

    // Left flat bottom edge to bottom-left corner
    path.lineTo(r, h);

    // Bottom-left corner
    path.quadraticBezierTo(0, h, 0, h - r);

    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant NotchedCardClipper oldClipper) =>
      oldClipper.cornerRadius != cornerRadius ||
      oldClipper.notchBaseHalfWidth != notchBaseHalfWidth ||
      oldClipper.notchTopHalfWidth != notchTopHalfWidth ||
      oldClipper.notchDepth != notchDepth;
}

class _NotchedCardShadowPainter extends CustomPainter {
  final CustomClipper<Path> clipper;
  final Color shadowColor;
  final double elevation;

  _NotchedCardShadowPainter({
    required this.clipper,
    required this.shadowColor,
    this.elevation = 6.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final path = clipper.getClip(size);
    canvas.drawShadow(path, shadowColor, elevation, false);
  }

  @override
  bool shouldRepaint(covariant _NotchedCardShadowPainter oldDelegate) => false;
}

class _PromoCard extends StatefulWidget {
  final PromoSlide slide;

  const _PromoCard({required this.slide});

  @override
  State<_PromoCard> createState() => _PromoCardState();
}

class _PromoCardState extends State<_PromoCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 100),
      reverseDuration: const Duration(milliseconds: 150),
    );
    _scale = Tween<double>(begin: 1.0, end: 0.98).animate(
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
    final slide = widget.slide;

    return GestureDetector(
      onTapDown: (_) => _ctrl.forward(),
      onTapUp: (_) {
        _ctrl.reverse();
        slide.onTap?.call();
      },
      onTapCancel: () => _ctrl.reverse(),
      child: AnimatedBuilder(
        animation: _scale,
        builder: (context, child) => Transform.scale(
          scale: _scale.value,
          child: child,
        ),
        child: Container(
          // Straight rectangular card (corners are clipped by the outer frame)
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: slide.gradient,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Stack(
            children: [
              // Decorative background glow accents
              Positioned(
                right: -30,
                top: -30,
                child: Container(
                  width: 140,
                  height: 140,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.09),
                  ),
                ),
              ),
              Positioned(
                right: 30,
                bottom: -40,
                child: Container(
                  width: 100,
                  height: 100,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.06),
                  ),
                ),
              ),
              // Main content layout with bottom padding accommodating the notch
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
                child: Row(
                  children: [
                    // Left Column: Badge, Title, Subtitle, CTA Button
                    Expanded(
                      flex: 6,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.max,
                        children: [
                          if (slide.badgeText != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 3.5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.22),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.35),
                                  width: 0.8,
                                ),
                              ),
                              child: Text(
                                slide.badgeText!,
                                style: GoogleFonts.inter(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.2,
                                ),
                              ),
                            ),
                          const SizedBox(height: 5),
                          Text(
                            slide.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                              height: 1.15,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            slide.subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              color: Colors.white.withValues(alpha: 0.9),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              height: 1.2,
                            ),
                          ),
                          const Spacer(),
                          if (slide.buttonText != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 13,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(20),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.12),
                                    blurRadius: 6,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    slide.buttonText!,
                                    style: GoogleFonts.inter(
                                      color: const Color(0xFF111827),
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.1,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(
                                    Icons.arrow_forward_rounded,
                                    size: 12,
                                    color: Color(0xFF111827),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 4,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          if (slide.tagline != null)
                            Text(
                              slide.tagline!,
                              textAlign: TextAlign.right,
                              style: GoogleFonts.inter(
                                color: Colors.white.withValues(alpha: 0.55),
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.1,
                                height: 1.25,
                              ),
                            )
                          else
                            const SizedBox.shrink(),
                          if (slide.icon != null)
                            Container(
                                  width: 58,
                                  height: 58,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Colors.white.withValues(alpha: 0.14),
                                    border: Border.all(
                                      color: Colors.white.withValues(alpha: 0.2),
                                      width: 1,
                                    ),
                                  ),
                                  child: Center(
                                    child: Icon(
                                      slide.icon,
                                      size: 30,
                                      color: Colors.white.withValues(alpha: 0.95),
                                    ),
                                  ),
                                )
                              else
                                const SizedBox.shrink(),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
  }
}

// ─── Empty State Widget ─────────────────────────────────────────
/// Full-screen illustrated empty state (ShopFlow pattern).
class EmptyStateWidget extends StatelessWidget {
  const EmptyStateWidget({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.action,
    this.actionLabel,
    this.iconColor,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? action;
  final String? actionLabel;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: AppTheme.primarySoft,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 44,
                color: iconColor ?? AppTheme.primary,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              title,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: AppTheme.text,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 14,
                color: AppTheme.muted,
                height: 1.5,
              ),
            ),
            if (action != null && actionLabel != null) ...[
              const SizedBox(height: 28),
              AppGradientButton(
                onTap: action!,
                label: actionLabel!,
                width: 200,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ─── Gradient Button ─────────────────────────────────────────────
/// Premium gradient primary CTA button.
class AppGradientButton extends StatelessWidget {
  const AppGradientButton({
    super.key,
    required this.onTap,
    required this.label,
    this.width,
    this.height = 52,
    this.isLoading = false,
    this.icon,
    this.gradient,
  });

  final VoidCallback onTap;
  final String label;
  final double? width;
  final double height;
  final bool isLoading;
  final IconData? icon;
  final LinearGradient? gradient;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: isLoading
          ? null
          : () {
              HapticFeedback.lightImpact();
              onTap();
            },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: width ?? double.infinity,
        height: height,
        decoration: BoxDecoration(
          gradient: gradient ?? AppTheme.gradientGreen,
          borderRadius: BorderRadius.circular(AppTheme.rMd),
          boxShadow: [
            BoxShadow(
              color: AppTheme.primary.withValues(alpha: 0.35),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Center(
          child: isLoading
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    valueColor: AlwaysStoppedAnimation(Colors.white),
                  ),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, color: Colors.white, size: 18),
                      const SizedBox(width: 8),
                    ],
                    Text(
                      label,
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        letterSpacing: 0.1,
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

// ─── Mode Pill Toggle ─────────────────────────────────────────────
/// Animated pill toggle for switching between two modes (e.g. Logistics / Marketplace).
///
/// Designed according to modern super-app best practices (e.g. Uber, Bolt, Grab):
/// - Concentric stadium capsule geometry with dedicated track.
/// - Tactile sliding pill indicator with ambient elevation.
/// - High contrast active typography and animated icon color transitions.
/// - Adaptive [onDark] styling for saturated/gradient headers (glassmorphism)
///   versus neutral surface sheets.
class ModePillToggle extends StatelessWidget {
  const ModePillToggle({
    super.key,
    required this.labels,
    required this.icons,
    required this.selectedIndex,
    required this.onChanged,
    this.onDark = false,
  }) : assert(labels.length == 2 && icons.length == 2);

  final List<String> labels;
  final List<IconData> icons;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Track appearance
    final trackColor = onDark
        ? Colors.black.withValues(alpha: 0.20)
        : (isDark ? AppTheme.darkSurfaceVariant : const Color(0xFFF1F5F2));
    final trackBorderColor = onDark
        ? Colors.white.withValues(alpha: 0.18)
        : (isDark ? AppTheme.darkBorder : const Color(0xFFE2E8E4));

    // Sliding indicator pill appearance
    final pillColor = onDark
        ? Colors.white
        : (isDark ? AppTheme.darkSurface : Colors.white);
    final pillShadow = onDark
        ? [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.22),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ]
        : [
            const BoxShadow(
              color: Color(0x14000000),
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
            const BoxShadow(
              color: Color(0x06000000),
              blurRadius: 1,
              offset: Offset(0, 1),
            ),
          ];

    // Colors for active & inactive states
    final activeTextColor = onDark
        ? AppTheme.primaryDark
        : AppTheme.primary;
    final inactiveTextColor = onDark
        ? Colors.white.withValues(alpha: 0.88)
        : (isDark ? AppTheme.darkMuted : const Color(0xFF6B7280));

    return Container(
      height: 46,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(23),
        border: Border.all(
          color: trackBorderColor,
          width: 1,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: selectedIndex == 0
                ? Alignment.centerLeft
                : Alignment.centerRight,
            child: FractionallySizedBox(
              widthFactor: 0.5,
              heightFactor: 1.0,
              child: Container(
                decoration: BoxDecoration(
                  color: pillColor,
                  borderRadius: BorderRadius.circular(19),
                  boxShadow: pillShadow,
                ),
              ),
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: List.generate(2, (i) {
              final active = i == selectedIndex;
              final targetColor = active ? activeTextColor : inactiveTextColor;

              return Expanded(
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    onChanged(i);
                  },
                  behavior: HitTestBehavior.opaque,
                  child: Center(
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeInOut,
                      style: GoogleFonts.inter(
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                        fontSize: 13.5,
                        letterSpacing: -0.1,
                        color: targetColor,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TweenAnimationBuilder<Color?>(
                            duration: const Duration(milliseconds: 200),
                            curve: Curves.easeInOut,
                            tween: ColorTween(end: targetColor),
                            builder: (context, color, child) {
                              return Icon(
                                icons[i],
                                size: 17,
                                color: color,
                              );
                            },
                          ),
                          const SizedBox(width: 7),
                          Text(
                            labels[i],
                            style: const TextStyle(height: 1.15),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}

// ─── Auth Hero Scaffold ──────────────────────────────────────────
/// Shared layout for passenger auth screens (login, registration, OTP
/// verification, forgot password): a dark green hero panel with the
/// brand mark or a back button, above a curved white sheet holding the
/// form card and any footer links. Extracted from the login screen so
/// every auth screen stays visually identical as the design evolves.
class AuthHeroScaffold extends StatelessWidget {
  const AuthHeroScaffold({
    super.key,
    required this.fadeAnimation,
    required this.slideAnimation,
    required this.heroTitle,
    required this.heroSubtitle,
    required this.formCard,
    this.footer = const [],
    this.onBack,
  });

  final Animation<double> fadeAnimation;
  final Animation<Offset> slideAnimation;
  final String heroTitle;
  final String heroSubtitle;
  final Widget formCard;
  final List<Widget> footer;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: double.infinity,
      color: AppTheme.primaryDark,
      child: SafeArea(
        bottom: false,
        child: FadeTransition(
          opacity: fadeAnimation,
          child: SlideTransition(
            position: slideAnimation,
            child: Column(
              children: [
                // ── Green hero panel ──────────────────────────
                SizedBox(
                  height: 200,
                  child: Stack(
                    children: [
                      Positioned(
                        top: -40,
                        right: -40,
                        child: Container(
                          width: 170,
                          height: 170,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: 0.06),
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: 10,
                        left: -50,
                        child: Container(
                          width: 150,
                          height: 150,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: 0.04),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(28, 20, 28, 0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                if (onBack != null)
                                  InkWell(
                                    onTap: onBack,
                                    borderRadius: BorderRadius.circular(12),
                                    child: Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color:
                                            Colors.white.withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: const Icon(
                                        Icons.arrow_back,
                                        color: Colors.white,
                                        size: 20,
                                      ),
                                    ),
                                  )
                                else
                                  const SizedBox.shrink(),
                                const Text(
                                  'caplog',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 20,
                                    letterSpacing: -0.5,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Text(
                              heroTitle,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 28,
                                letterSpacing: -0.8,
                                height: 1.15,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              heroSubtitle,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.72),
                                fontSize: 13,
                                height: 1.4,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                // ── Form panel ────────────────────────────────
                Expanded(
                  child: Container(
                    width: double.infinity,
                    decoration: const BoxDecoration(
                      color: Color(0xFFF7FAF8),
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(32),
                      ),
                    ),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 24, 24, 48),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 480),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(20),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(20),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.04),
                                      blurRadius: 16,
                                      offset: const Offset(0, 8),
                                    ),
                                  ],
                                ),
                                child: formCard,
                              ),
                              ...footer,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Quick Action Chip ─────────────────────────────────────────────
/// Tappable chip for home quick-actions row.
class QuickActionChip extends StatelessWidget {
  const QuickActionChip({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
    this.isActive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final bg = color ?? AppTheme.primary;
    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: isActive ? bg : bg.withValues(alpha: 0.1),
              shape: BoxShape.circle,
              boxShadow: isActive ? AppTheme.shadowSm : [],
            ),
            child: Icon(
              icon,
              size: 24,
              color: isActive ? Colors.white : bg,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppTheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

