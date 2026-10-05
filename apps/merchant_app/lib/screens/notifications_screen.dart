import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/utils/error_message.dart';
import 'package:core/utils/safe_map.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api_config.dart';
import '../services/merchant_badge_store.dart';

class MerchantNotificationsScreen extends StatefulWidget {
  const MerchantNotificationsScreen({super.key, this.apiClient});

  final ApiClient? apiClient;

  @override
  State<MerchantNotificationsScreen> createState() =>
      _MerchantNotificationsScreenState();
}

class _MerchantNotificationsScreenState
    extends State<MerchantNotificationsScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _notifications = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final token = context.read<AuthStore>().token;
    if (token == null) {
      setState(() {
        _loading = false;
        _error = 'You need to log in to see notifications.';
      });
      context.read<MerchantBadgeStore>().setUnreadNotifications(0);
      return;
    }

    try {
      final response = await _apiClient(token).get('/notifications');
      if (!mounted) return;
      final notifications = <Map<String, dynamic>>[];
      if (response['notifications'] is Iterable) {
        for (final item in response['notifications'] as Iterable) {
          if (item != null) notifications.add(safeMap(item));
        }
      }
      setState(() {
        _notifications = notifications;
        _loading = false;
      });
      _syncBadge();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = userFacingError(error);
      });
    }
  }

  void _syncBadge() {
    final unread =
        _notifications.where((item) => item['unread'] == true).length;
    context.read<MerchantBadgeStore>().setUnreadNotifications(unread);
  }

  ApiClient _apiClient(String token) =>
      widget.apiClient ?? ApiClient(baseUrl: apiBase, authToken: token);

  Future<void> _markAllRead() async {
    if (!_notifications.any((item) => item['unread'] == true)) return;
    final token = context.read<AuthStore>().token;
    if (token == null) return;

    final previous = _notifications
        .map((notification) => Map<String, dynamic>.from(notification))
        .toList(growable: false);

    setState(() {
      _notifications = _notifications.map((item) {
        final copy = Map<String, dynamic>.from(item);
        copy['unread'] = false;
        return copy;
      }).toList();
    });
    _syncBadge();

    try {
      await _apiClient(token).post('/notifications/read/all', {});
    } catch (error) {
      if (!mounted) return;
      setState(() => _notifications = previous);
      _syncBadge();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            userMessage(error, fallback: 'Unable to mark notifications as read right now.'),
          ),
        ),
      );
    }
  }

  Future<void> _markRead(Map<String, dynamic> notification) async {
    if (notification['unread'] != true) return;
    final token = context.read<AuthStore>().token;
    if (token == null) return;

    setState(() => notification['unread'] = false);
    _syncBadge();
    try {
      await _apiClient(token)
          .post('/notifications/${notification['id']}/read', {});
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(userFacingError(error))),
      );
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final unread =
        _notifications.where((item) => item['unread'] == true).length;
    return ResponsiveScaffold(
      body: Column(
        children: [
          PremiumHeader(
            title: 'Notifications',
            subtitle: '$unread unread updates',
            onBack: Navigator.canPop(context) ? () => Navigator.maybePop(context) : null,
            actions: [
              IconButton(
                onPressed: unread == 0 ? null : _markAllRead,
                icon: const Icon(Icons.done_all_rounded),
                color: Colors.white,
                disabledColor: Colors.white54,
                tooltip: 'Mark all as read',
              ),
            ],
          ),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 800),
                child: _loading && _notifications.isEmpty
                    ? _buildLoader()
                    : _notifications.isEmpty
                        ? (_error != null
                            ? ListView(
                                padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
                                children: [
                                  NetworkErrorNotice(
                                    message: _error!,
                                    onRetry: _load,
                                    onSignIn: isAuthError(_error)
                                        ? () => Navigator.pushNamed(
                                            context, '/login')
                                        : null,
                                  ),
                                ],
                              )
                            : _buildEmptyState())
                        : RefreshIndicator(
                            onRefresh: _load,
                            color: AppTheme.primary,
                            child: ListView.separated(
                              padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
                              itemCount:
                                  _notifications.length + (_error == null ? 0 : 1),
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 12),
                              itemBuilder: (context, index) {
                                if (_error != null && index == 0) {
                                  return NetworkErrorNotice(
                                    message: _error!,
                                    stale: true,
                                    onRetry: _load,
                                    onSignIn: isAuthError(_error)
                                        ? () => Navigator.pushNamed(
                                            context, '/login')
                                        : null,
                                  );
                                }
                                final notificationIndex =
                                    index - (_error == null ? 0 : 1);
                                final notification =
                                    _notifications[notificationIndex];
                                return SlideUpItem(
                                  index: notificationIndex,
                                  child: _MerchantNotificationCard(
                                    data: notification,
                                    onTap: () => _markRead(notification),
                                  ),
                                );
                              },
                            ),
                          ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoader() {
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: 5,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (_, __) => const SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ShimmerLoader(width: 160, height: 16),
            SizedBox(height: 12),
            ShimmerLoader(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    final hasError = _error != null;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: hasError ? AppTheme.errorLight : AppTheme.primarySoft,
                shape: BoxShape.circle,
              ),
              child: Icon(
                hasError
                    ? Icons.error_outline_rounded
                    : Icons.notifications_none_rounded,
                size: 56,
                color: hasError ? AppTheme.error : AppTheme.primary,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              hasError ? 'Unable to load notifications' : 'All caught up',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              _error ?? 'No new notifications at the moment.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppTheme.muted),
            ),
            const SizedBox(height: 24),
            FilledButton(onPressed: _load, child: const Text('Refresh')),
          ],
        ),
      ),
    );
  }
}

class _MerchantNotificationCard extends StatelessWidget {
  const _MerchantNotificationCard({required this.data, required this.onTap});

  final Map<String, dynamic> data;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final unread = data['unread'] == true;
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: (unread ? AppTheme.primary : AppTheme.muted)
                  .withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(AppTheme.rMd),
            ),
            child: Icon(
              _notificationIcon(data['icon']?.toString()),
              color: unread ? AppTheme.primary : AppTheme.muted,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        data['title']?.toString() ?? '',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight:
                              unread ? FontWeight.w800 : FontWeight.w700,
                        ),
                      ),
                    ),
                    if (unread)
                      Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          color: AppTheme.accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  data['body']?.toString() ?? '',
                  style: const TextStyle(color: AppTheme.textSecondary),
                ),
                const SizedBox(height: 10),
                Text(
                  _relativeTime(data['timestamp']?.toString()),
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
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

IconData _notificationIcon(String? type) {
  return switch (type) {
    'payment' || 'earnings' => Icons.account_balance_wallet_rounded,
    'promo' => Icons.local_offer_rounded,
    'delivery' || 'ride' => Icons.local_shipping_rounded,
    _ => Icons.notifications_rounded,
  };
}

String _relativeTime(String? value) {
  final time = value == null ? null : DateTime.tryParse(value);
  if (time == null) return '';
  final difference = DateTime.now().difference(time);
  if (difference.inMinutes < 60) {
    final minutes = difference.inMinutes.clamp(1, 59);
    return '$minutes ${minutes == 1 ? 'min' : 'mins'} ago';
  }
  if (difference.inHours < 24) {
    final hours = difference.inHours;
    return '$hours ${hours == 1 ? 'hour' : 'hours'} ago';
  }
  final days = difference.inDays;
  if (days < 7) {
    return '$days ${days == 1 ? 'day' : 'days'} ago';
  }
  return '${time.day}/${time.month}/${time.year}';
}
