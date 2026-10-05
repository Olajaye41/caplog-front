import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'theme.dart';
import 'ui_primitives.dart';

// ─── Marketplace Banner Card ─────────────────────────────────────
/// Full-bleed image card with gradient overlay, title and optional subtitle.
/// Used in the featured merchants row of MarketplaceHubScreen.
class MarketplaceBannerCard extends StatefulWidget {
  final String? imageUrl;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final double width;
  final double height;

  const MarketplaceBannerCard({
    super.key,
    this.imageUrl,
    required this.title,
    this.subtitle,
    this.onTap,
    this.width = 260,
    this.height = 140,
  });

  @override
  State<MarketplaceBannerCard> createState() => _MarketplaceBannerCardState();
}

class _MarketplaceBannerCardState extends State<MarketplaceBannerCard>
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
    _scale = Tween<double>(begin: 1.0, end: 0.96).animate(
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
    return GestureDetector(
      onTapDown: (_) => _ctrl.forward(),
      onTapUp: (_) {
        _ctrl.reverse();
        widget.onTap?.call();
      },
      onTapCancel: () => _ctrl.reverse(),
      child: AnimatedBuilder(
        animation: _scale,
        builder: (context, child) => Transform.scale(
          scale: _scale.value,
          child: child,
        ),
        child: Semantics(
          button: widget.onTap != null,
          label: widget.title,
          child: Container(
            width: widget.width,
            height: widget.height,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTheme.rLg),
              boxShadow: AppTheme.shadowMd,
              color: AppTheme.secondarySoft,
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (widget.imageUrl != null)
                  Image.network(
                    widget.imageUrl!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _fallbackBg(),
                  )
                else
                  _fallbackBg(),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.68),
                        ],
                        stops: const [0.35, 1.0],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 12,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                          letterSpacing: -0.2,
                        ),
                      ),
                      if (widget.subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          widget.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontWeight: FontWeight.w500,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _fallbackBg() => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [AppTheme.primary, AppTheme.secondary],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: const Center(
          child: Icon(Icons.storefront_rounded, color: Colors.white, size: 40),
        ),
      );
}

// ─── Merchant Chip ───────────────────────────────────────────────
class MerchantChip extends StatelessWidget {
  final String name;
  final String? imageUrl;
  final String category;
  final int? estimatedMinutes;
  final bool isOpen;
  final VoidCallback? onTap;

  const MerchantChip({
    super.key,
    required this.name,
    this.imageUrl,
    required this.category,
    this.estimatedMinutes,
    this.isOpen = true,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      label:
          '$name, $category${estimatedMinutes != null ? (estimatedMinutes == 0 ? ", Instant" : ", $estimatedMinutes min") : ""}${isOpen ? "" : ", Closed"}',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 110,
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(AppTheme.rMd),
            boxShadow: AppTheme.shadowSm,
            border: Border.all(color: AppTheme.borderLight),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(AppTheme.rMd),
                ),
                child: SizedBox(
                  height: 72,
                  width: double.infinity,
                  child: imageUrl != null
                      ? Image.network(
                          imageUrl!,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => _fallback(),
                        )
                      : _fallback(),
                ),
              ),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                        color: isOpen ? AppTheme.text : AppTheme.muted,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      estimatedMinutes != null
                          ? '$category · ${estimatedMinutes == 0 ? "Instant" : "${estimatedMinutes}m"}'
                          : category,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        color: AppTheme.muted,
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

  Widget _fallback() => Container(
        color: AppTheme.primarySoft,
        child: const Center(
          child:
              Icon(Icons.storefront_rounded, color: AppTheme.primary, size: 28),
        ),
      );
}

// ─── Order Status Stepper ────────────────────────────────────────
enum OrderStepState { done, active, pending }

class OrderStep {
  final String label;
  final String? timestamp;
  final OrderStepState state;
  const OrderStep({required this.label, this.timestamp, required this.state});
}

class OrderStatusStepper extends StatelessWidget {
  final List<OrderStep> steps;
  const OrderStatusStepper({super.key, required this.steps});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: steps.asMap().entries.map((e) {
          return _StepRow(step: e.value, isLast: e.key == steps.length - 1);
        }).toList(),
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  final OrderStep step;
  final bool isLast;
  const _StepRow({required this.step, required this.isLast});

  @override
  Widget build(BuildContext context) {
    final isDone = step.state == OrderStepState.done;
    final isActive = step.state == OrderStepState.active;
    final dotColor =
        (isDone || isActive) ? AppTheme.primary : AppTheme.border;
    final lineColor = isDone ? AppTheme.primary : AppTheme.border;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 28,
            child: Column(
              children: [
                const SizedBox(height: 4),
                isActive
                    ? PulsingDot(color: AppTheme.primary, size: 12)
                    : Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: isDone ? AppTheme.primary : Colors.transparent,
                          shape: BoxShape.circle,
                          border: Border.all(color: dotColor, width: 2),
                        ),
                        child: isDone
                            ? const Icon(Icons.check_rounded,
                                size: 8, color: Colors.white)
                            : null,
                      ),
                if (!isLast)
                  Expanded(
                    child: Center(
                        child: Container(width: 2, color: lineColor)),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 18),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      step.label,
                      style: GoogleFonts.inter(
                        fontWeight:
                            isActive ? FontWeight.w700 : FontWeight.w500,
                        fontSize: 14,
                        color: isActive
                            ? AppTheme.text
                            : isDone
                                ? AppTheme.textSecondary
                                : AppTheme.muted,
                      ),
                    ),
                  ),
                  if (step.timestamp != null)
                    Text(
                      step.timestamp!,
                      style: GoogleFonts.inter(
                          fontSize: 12, color: AppTheme.muted),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Cart FAB ────────────────────────────────────────────────────
class CartFAB extends StatelessWidget {
  final int itemCount;
  final double totalPrice;
  final VoidCallback onTap;
  final EdgeInsetsGeometry margin;

  const CartFAB({
    super.key,
    required this.itemCount,
    required this.totalPrice,
    required this.onTap,
    this.margin = const EdgeInsets.fromLTRB(20, 0, 20, 20),
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedSlide(
      duration: const Duration(milliseconds: 300),
      curve: AppTheme.curveSnap,
      offset: itemCount == 0 ? const Offset(0, 1.5) : Offset.zero,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: itemCount == 0 ? 0 : 1,
        child: Padding(
          padding: margin,
          child: Semantics(
            button: true,
            label:
                '$itemCount items in cart, ₦${totalPrice.toStringAsFixed(0)}. Tap to checkout.',
            child: GestureDetector(
              onTap: itemCount > 0
                  ? () {
                      HapticFeedback.mediumImpact();
                      onTap();
                    }
                  : null,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppTheme.primary, AppTheme.primaryDark],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(AppTheme.rXl),
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.primary.withValues(alpha: 0.35),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '$itemCount',
                        style: GoogleFonts.inter(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'View Cart',
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '₦${totalPrice.toStringAsFixed(0)}',
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Icon(Icons.arrow_forward_ios_rounded,
                        color: Colors.white, size: 14),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Rating Stars ────────────────────────────────────────────────
class RatingStars extends StatelessWidget {
  final double rating;
  final int? reviewCount;
  final double size;
  final bool compact;

  const RatingStars({
    super.key,
    required this.rating,
    this.reviewCount,
    this.size = 14,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final filled = rating.floor();
    final hasHalf = (rating - filled) >= 0.5;

    return Semantics(
      label:
          '${rating.toStringAsFixed(1)} out of 5 stars${reviewCount != null ? ", $reviewCount reviews" : ""}',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (int i = 1; i <= 5; i++)
            ExcludeSemantics(
              child: Icon(
                i <= filled
                    ? Icons.star_rounded
                    : (i == filled + 1 && hasHalf)
                        ? Icons.star_half_rounded
                        : Icons.star_outline_rounded,
                color: const Color(0xFFF59E0B),
                size: size,
              ),
            ),
          if (!compact) ...[
            const SizedBox(width: 4),
            Text(
              rating.toStringAsFixed(1),
              style: GoogleFonts.inter(
                fontSize: size - 1,
                fontWeight: FontWeight.w700,
                color: AppTheme.text,
              ),
            ),
            if (reviewCount != null) ...[
              const SizedBox(width: 3),
              Text(
                '($reviewCount)',
                style: GoogleFonts.inter(
                    fontSize: size - 2, color: AppTheme.muted),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
