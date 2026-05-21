import 'dart:async';
import 'package:flutter/material.dart';
import 'package:core/api_client.dart';
import 'package:core/models/merchant_order.dart';
import 'package:core/services/polling.dart';
import 'package:core/theme.dart';
import 'package:provider/provider.dart';
import 'package:core/auth_store.dart';
import 'package:google_fonts/google_fonts.dart';
import '../api_config.dart';

class MerchantOrderTrackingScreen extends StatefulWidget {
  const MerchantOrderTrackingScreen({super.key});

  @override
  State<MerchantOrderTrackingScreen> createState() => _MerchantOrderTrackingScreenState();
}

class _MerchantOrderTrackingScreenState extends State<MerchantOrderTrackingScreen>
    with TickerProviderStateMixin {
  int? _orderId;
  MerchantOrder? _order;
  late Poller<MerchantOrder> _poller;
  Timer? _countdownTimer;
  Duration _remaining = Duration.zero;
  late AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is int && _orderId == null) {
      _orderId = args;
      _initPoller();
    }
  }

  void _initPoller() {
    final token = context.read<AuthStore>().token;
    _poller = Poller(
      fn: () async {
        final api = ApiClient(baseUrl: apiBase, authToken: token);
        final response = await api.get('/merchant-orders/$_orderId');
        return MerchantOrder.fromJson(Map<String, dynamic>.from(response['order']));
      },
      onData: (data) {
        setState(() => _order = data);
        _startCountdown(data);
      },
      interval: const Duration(seconds: 5),
    );
    _poller.start(runImmediately: true);
  }

  void _startCountdown(MerchantOrder order) {
    _countdownTimer?.cancel();
    if (order.confirmedAt == null || order.estimatedPrepMinutes == null) return;
    final readyAt = order.confirmedAt!.add(Duration(minutes: order.estimatedPrepMinutes!));
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final rem = readyAt.difference(DateTime.now().toUtc());
      if (!mounted) return;
      setState(() => _remaining = rem.isNegative ? Duration.zero : rem);
    });
  }

  @override
  void dispose() {
    _poller.stop();
    _countdownTimer?.cancel();
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_order == null) {
      return Scaffold(
        backgroundColor: AppTheme.bg,
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final order = _order!;
    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: CustomScrollView(
        slivers: [
          _buildAppBar(order),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildStatusCard(order),
                  const SizedBox(height: 20),
                  if (order.status == MerchantOrderStatus.confirmed)
                    _buildCountdownCard(),
                  if (order.rideId != null)
                    _buildTrackRiderCard(order),
                  const SizedBox(height: 20),
                  _buildTimeline(order),
                  const SizedBox(height: 20),
                  _buildOrderSummary(order),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  SliverAppBar _buildAppBar(MerchantOrder order) {
    return SliverAppBar(
      expandedHeight: 140,
      pinned: true,
      backgroundColor: AppTheme.primary,
      flexibleSpace: FlexibleSpaceBar(
        titlePadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        title: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              order.merchantName,
              style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white),
            ),
            Text(
              'Order #${order.id}',
              style: GoogleFonts.inter(fontSize: 12, color: Colors.white70),
            ),
          ],
        ),
        background: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppTheme.primary, Color(0xFF1B5E20)],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStatusCard(MerchantOrder order) {
    final info = _statusInfo(order.status);
    return AnimatedBuilder(
      animation: _pulseCtrl,
      builder: (_, __) {
        return Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: info['color'],
            borderRadius: BorderRadius.circular(AppTheme.rLg),
            boxShadow: [
              BoxShadow(
                color: (info['iconColor'] as Color).withOpacity(0.15 + 0.05 * _pulseCtrl.value),
                blurRadius: 20 + 10 * _pulseCtrl.value,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: (info['iconColor'] as Color).withOpacity(0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(info['icon'] as IconData, color: info['iconColor'] as Color, size: 28),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      info['title'] as String,
                      style: GoogleFonts.inter(fontSize: 17, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      info['subtitle'] as String,
                      style: GoogleFonts.inter(fontSize: 13, color: AppTheme.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCountdownCard() {
    final mins = _remaining.inMinutes;
    final secs = _remaining.inSeconds % 60;
    final isExpiring = _remaining.inMinutes < 5;

    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isExpiring
              ? [const Color(0xFFFFF3E0), const Color(0xFFFFE0B2)]
              : [const Color(0xFFE8F5E9), const Color(0xFFC8E6C9)],
        ),
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        border: Border.all(
          color: isExpiring ? AppTheme.warning : AppTheme.success,
          width: 1.5,
        ),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                isExpiring ? Icons.local_shipping_rounded : Icons.timer_rounded,
                color: isExpiring ? AppTheme.warning : AppTheme.success,
                size: 18,
              ),
              const SizedBox(width: 8),
              Text(
                isExpiring ? 'Rider being dispatched soon!' : 'Estimated preparation time',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: isExpiring ? AppTheme.warning : AppTheme.success,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _timeBox(mins.toString().padLeft(2, '0'), 'MIN'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  ':',
                  style: GoogleFonts.inter(fontSize: 36, fontWeight: FontWeight.w900, color: AppTheme.text),
                ),
              ),
              _timeBox(secs.toString().padLeft(2, '0'), 'SEC'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _timeBox(String value, String label) {
    return Column(
      children: [
        Container(
          width: 72,
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppTheme.rMd),
            boxShadow: AppTheme.shadowSm,
          ),
          child: Text(
            value,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(fontSize: 32, fontWeight: FontWeight.w900, color: AppTheme.text),
          ),
        ),
        const SizedBox(height: 6),
        Text(label, style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600, color: AppTheme.muted, letterSpacing: 1)),
      ],
    );
  }

  Widget _buildTrackRiderCard(MerchantOrder order) {
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [AppTheme.primary, Color(0xFF1B5E20)]),
        borderRadius: BorderRadius.circular(AppTheme.rLg),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.rLg),
          onTap: () => Navigator.pushNamed(
            context,
            '/live-tracking',
            arguments: {'ride_id': order.rideId, 'ride': order.ride},
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.delivery_dining_rounded, color: Colors.white, size: 26),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Track Your Rider', style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white)),
                      Text('Rider is on the way', style: GoogleFonts.inter(fontSize: 12, color: Colors.white70)),
                    ],
                  ),
                ),
                const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white, size: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTimeline(MerchantOrder order) {
    final steps = [
      (MerchantOrderStatus.pending,      Icons.shopping_cart_outlined,       'Order Placed',       'Waiting for merchant'),
      (MerchantOrderStatus.confirmed,    Icons.check_circle_outline,         'Order Confirmed',    'Merchant accepted your order'),
      (MerchantOrderStatus.preparing,    Icons.soup_kitchen_outlined,        'Preparing',          'Getting your order ready'),
      (MerchantOrderStatus.readyForPickup, Icons.inventory_2_outlined,       'Ready for Pickup',   'Rider is collecting your order'),
      (MerchantOrderStatus.pickedUp,     Icons.delivery_dining_rounded,      'On the Way',         'Rider heading to you'),
      (MerchantOrderStatus.delivered,    Icons.check_circle_rounded,         'Delivered',          'Enjoy your order!'),
    ];

    final currentIndex = steps.indexWhere((s) => s.$1 == order.status);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        boxShadow: AppTheme.shadowSm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Order Progress', style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 20),
          ...steps.asMap().entries.map((entry) {
            final i = entry.key;
            final (_, icon, title, subtitle) = entry.value;
            final isDone = i < currentIndex;
            final isCurrent = i == currentIndex;
            final isLast = i == steps.length - 1;

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 400),
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: isDone || isCurrent ? AppTheme.primary : AppTheme.surfaceVariant,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        isDone ? Icons.check_rounded : icon,
                        color: isDone || isCurrent ? Colors.white : AppTheme.muted,
                        size: 18,
                      ),
                    ),
                    if (!isLast)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 400),
                        width: 2,
                        height: 36,
                        color: isDone ? AppTheme.primary : AppTheme.border,
                      ),
                  ],
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(bottom: isLast ? 0 : 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 8),
                        Text(
                          title,
                          style: GoogleFonts.inter(
                            fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w600,
                            color: isDone || isCurrent ? AppTheme.text : AppTheme.muted,
                            fontSize: 14,
                          ),
                        ),
                        if (isCurrent) ...[
                          const SizedBox(height: 4),
                          Text(subtitle, style: GoogleFonts.inter(fontSize: 12, color: AppTheme.muted)),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            );
          }),
        ],
      ),
    );
  }

  Widget _buildOrderSummary(MerchantOrder order) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        boxShadow: AppTheme.shadowSm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Order Summary', style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 16),
          ...order.items.map((item) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('${item.quantity}× ${item.name}', style: GoogleFonts.inter(fontSize: 14)),
                Text('₦${(item.price * item.quantity).toStringAsFixed(0)}', style: GoogleFonts.inter(fontWeight: FontWeight.w600)),
              ],
            ),
          )),
          const Divider(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Delivery Fee', style: GoogleFonts.inter(color: AppTheme.muted)),
              Text('₦${order.deliveryFee.toStringAsFixed(0)}', style: GoogleFonts.inter()),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Total', style: GoogleFonts.inter(fontWeight: FontWeight.w800, fontSize: 16)),
              Text('₦${order.total.toStringAsFixed(0)}',
                  style: GoogleFonts.inter(fontWeight: FontWeight.w800, fontSize: 16, color: AppTheme.primary)),
            ],
          ),
          if (order.deliveryAddress.isNotEmpty) ...[
            const Divider(height: 24),
            Row(
              children: [
                const Icon(Icons.location_on_rounded, color: AppTheme.primary, size: 18),
                const SizedBox(width: 8),
                Expanded(child: Text(order.deliveryAddress, style: GoogleFonts.inter(fontSize: 13, color: AppTheme.muted))),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Map<String, dynamic> _statusInfo(MerchantOrderStatus status) => switch (status) {
    MerchantOrderStatus.pending => {
      'title': 'Waiting for Merchant',
      'subtitle': 'Your order is being reviewed',
      'icon': Icons.hourglass_top_rounded,
      'iconColor': Colors.orange,
      'color': const Color(0xFFFFF8E1),
    },
    MerchantOrderStatus.confirmed => {
      'title': 'Order Accepted! 🎉',
      'subtitle': _order?.estimatedPrepMinutes != null
          ? 'Ready in ~${_order!.estimatedPrepMinutes} minutes'
          : 'Merchant is preparing your order',
      'icon': Icons.check_circle_rounded,
      'iconColor': AppTheme.success,
      'color': const Color(0xFFE8F5E9),
    },
    MerchantOrderStatus.preparing => {
      'title': 'Being Prepared',
      'subtitle': 'Your order is being packed',
      'icon': Icons.soup_kitchen_rounded,
      'iconColor': AppTheme.primary,
      'color': AppTheme.primarySoft,
    },
    MerchantOrderStatus.readyForPickup => {
      'title': 'Ready — Rider Dispatched',
      'subtitle': 'A rider is on the way to collect your order',
      'icon': Icons.delivery_dining_rounded,
      'iconColor': AppTheme.info,
      'color': const Color(0xFFE3F2FD),
    },
    MerchantOrderStatus.pickedUp => {
      'title': 'On the Way!',
      'subtitle': 'Your rider is heading to you',
      'icon': Icons.directions_bike_rounded,
      'iconColor': AppTheme.primary,
      'color': AppTheme.primarySoft,
    },
    MerchantOrderStatus.delivered => {
      'title': 'Delivered ✓',
      'subtitle': 'Enjoy your order!',
      'icon': Icons.celebration_rounded,
      'iconColor': AppTheme.success,
      'color': const Color(0xFFE8F5E9),
    },
    _ => {
      'title': 'Order Update',
      'subtitle': status.name,
      'icon': Icons.info_outline_rounded,
      'iconColor': AppTheme.muted,
      'color': AppTheme.surfaceSubtle,
    },
  };
}
