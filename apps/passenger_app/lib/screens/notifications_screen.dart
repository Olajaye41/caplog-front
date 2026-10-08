import 'dart:async';

import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/simulation/trip_simulation.dart';
import 'package:core/theme.dart';
import 'package:core/utils/error_message.dart';
import 'package:core/utils/safe_map.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api_config.dart';
import '../services/passenger_badge_store.dart';
import 'package:core/ui_primitives.dart';

class PassengerNotificationsScreen extends StatefulWidget {
  const PassengerNotificationsScreen({super.key, this.apiClient});

  final ApiClient? apiClient;

  @override
  State<PassengerNotificationsScreen> createState() =>
      _PassengerNotificationsScreenState();
}

class _PassengerNotificationsScreenState
    extends State<PassengerNotificationsScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _notifications = const [];
  List<Map<String, dynamic>> _categorySettings = const [];
  List<Map<String, dynamic>> _deliverySettings = const [];
  String? _updatingPreferenceKey;
  StreamSubscription<TripSimulationNotification>? _simulationSub;

  @override
  void initState() {
    super.initState();
    final simulation = TripSimulationService.instance;
    _simulationSub = simulation.notifications.listen((notification) {
      if (_shouldSurfaceSimulationNotification(notification)) {
        _appendSimulationNotification(notification);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadAll());
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final auth = context.read<AuthStore>();
    final token = auth.token;
    if (token == null) {
      setState(() {
        _loading = false;
        _error = 'You need to log in to see notifications.';
      });
      context.read<PassengerBadgeStore>().setUnreadNotifications(0);
      return;
    }
    final api = _apiClient(token);
    try {
      final res = await api.get('/notifications');
      if (!mounted) return;
      final notifications = <Map<String, dynamic>>[];
      if (res is Map && res['notifications'] is Iterable) {
        for (final item in res['notifications']) {
          if (item != null) {
            notifications.add(safeMap(item));
          }
        }
      }
      final settings = safeMap(res is Map ? res['settings'] : null);
      setState(() {
        _notifications = notifications;
        _categorySettings = _normalizeSettings(settings['categories']);
        _deliverySettings = _normalizeSettings(settings['delivery']);
        _loading = false;
      });
      final unreadCount =
          notifications.where((n) => n['unread'] == true).length;
      context.read<PassengerBadgeStore>().setUnreadNotifications(unreadCount);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = userFacingError(err);
        _loading = false;
      });
    }
  }

  @override
  void dispose() {
    _simulationSub?.cancel();
    super.dispose();
  }

  bool _shouldSurfaceSimulationNotification(
      TripSimulationNotification notification) {
    if (notification.audience == TripSimulationAudience.driver) {
      return false;
    }
    return notification.type == TripSimulationNotificationType.driverArrived ||
        notification.type == TripSimulationNotificationType.tripStarted ||
        notification.type == TripSimulationNotificationType.tripEnded;
  }

  void _appendSimulationNotification(TripSimulationNotification notification) {
    final entry = {
      'id': 'sim-${notification.timestamp.millisecondsSinceEpoch}',
      'title': notification.title,
      'message': notification.body,
      'category': 'ride',
      'timestamp': notification.timestamp.toIso8601String(),
      'unread': true,
    };
    setState(() {
      _notifications = [entry, ..._notifications];
    });
    context.read<PassengerBadgeStore>().incrementUnreadNotifications();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(notification.body)),
      );
    }
  }

  List<Map<String, dynamic>> _normalizeSettings(dynamic raw) {
    if (raw is List) {
      return raw.whereType<Map>().map(safeMap).toList();
    }
    return [];
  }

  Future<void> _markAllRead() async {
    if (!_notifications.any((notification) => notification['unread'] == true)) {
      return;
    }
    final auth = context.read<AuthStore>();
    if (auth.token == null) return;

    final previous = _notifications
        .map((notification) =>
            Map<String, dynamic>.from(safeMap(notification)))
        .toList(growable: false);
    setState(() {
      _notifications = _notifications.map((n) {
        final copy = Map<String, dynamic>.from(safeMap(n));
        copy['unread'] = false;
        return copy;
      }).toList();
    });
    context.read<PassengerBadgeStore>().clearUnreadNotifications();
    try {
      final api = _apiClient(auth.token!);
      await api.post('/notifications/read/all', {});
    } catch (error) {
      if (!mounted) return;
      final previousById = {
        for (final notification in previous) notification['id']: notification,
      };
      setState(() {
        _notifications = _notifications.map((n) {
          final prev = previousById[n['id']];
          if (prev == null) return n;
          final copy = Map<String, dynamic>.from(safeMap(n));
          copy['unread'] = prev['unread'];
          return copy;
        }).toList();
      });
      final restoredUnread =
          _notifications.where((n) => n['unread'] == true).length;
      context
          .read<PassengerBadgeStore>()
          .setUnreadNotifications(restoredUnread);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            userMessage(error, fallback: 'Unable to mark notifications as read right now.'),
          ),
        ),
      );
    }
  }

  Future<void> _togglePreference(
    String section,
    String id,
    bool enabled,
  ) async {
    final auth = context.read<AuthStore>();
    if (auth.token == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please login to update preferences.')),
      );
      return;
    }

    final key = '$section:$id';
    final previous = _copySettings(section);
    _applySetting(section, id, enabled);
    setState(() => _updatingPreferenceKey = key);

    final api = _apiClient(auth.token!);
    try {
      await api.post('/notifications/preferences', {
        'section': section,
        'id': id,
        'enabled': enabled,
      });
    } catch (err) {
      if (!mounted) return;
      _restoreSettings(section, previous);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:
              Text(userMessage(err, fallback: 'Unable to update preferences right now.')),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _updatingPreferenceKey = null);
      }
    }
  }

  List<Map<String, dynamic>> _copySettings(String section) {
    final source =
        section == 'categories' ? _categorySettings : _deliverySettings;
    return source
        .map((item) => Map<String, dynamic>.from(safeMap(item)))
        .toList(growable: false);
  }

  ApiClient _apiClient(String token) =>
      widget.apiClient ?? ApiClient(baseUrl: apiBase, authToken: token);

  void _restoreSettings(String section, List<Map<String, dynamic>> values) {
    setState(() {
      if (section == 'categories') {
        _categorySettings = values;
      } else {
        _deliverySettings = values;
      }
    });
  }

  void _applySetting(String section, String id, bool enabled) {
    setState(() {
      final target =
          section == 'categories' ? _categorySettings : _deliverySettings;
      for (final item in target) {
        if (item['id'] == id) {
          item['enabled'] = enabled;
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final unreadCount = _notifications.where((n) => n['unread'] == true).length;

    return ResponsiveScaffold(
      body: Column(
        children: [
          PremiumHeader(
            title: 'Notifications',
            subtitle: '$unreadCount unread updates',
            onBack: () {
              final navigator = Navigator.of(context);
              if (navigator.canPop()) {
                navigator.pop();
              } else {
                navigator.pushReplacementNamed('/home');
              }
            },
            actions: [
              IconButton(
                onPressed: _markAllRead,
                icon: const Icon(Icons.done_all_rounded,
                    color: Colors.white, size: 22),
                tooltip: 'Mark all as read',
              ),
              IconButton(
                onPressed: () => _showNotificationSettings(context),
                icon: const Icon(Icons.settings_suggest_rounded,
                    color: Colors.white, size: 22),
                tooltip: 'Settings',
              ),
            ],
          ),
          Expanded(
            child: _loading && _notifications.isEmpty
                ? _buildLoader()
                : RefreshIndicator(
                    onRefresh: _loadAll,
                    displacement: 20,
                    color: AppTheme.primary,
                    child: _notifications.isEmpty
                        ? (_error != null
                            ? ListView(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 20, 16, 32),
                                children: [
                                  NetworkErrorNotice(
                                    message: _error!,
                                    onRetry: _loadAll,
                                    onSignIn: isAuthError(_error)
                                        ? () => Navigator.pushNamed(
                                            context, '/login')
                                        : null,
                                  ),
                                ],
                              )
                            : _buildEmptyState())
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
                            itemCount: _notifications.length +
                                (_error == null ? 0 : 1),
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 12),
                            itemBuilder: (context, index) {
                              if (_error != null && index == 0) {
                                return NetworkErrorNotice(
                                  message: _error!,
                                  stale: true,
                                  onRetry: _loadAll,
                                  onSignIn: isAuthError(_error)
                                      ? () => Navigator.pushNamed(
                                          context, '/login')
                                      : null,
                                );
                              }
                              final notificationIndex =
                                  index - (_error == null ? 0 : 1);
                              return SlideUpItem(
                                index: notificationIndex,
                                child: _NotificationCard(
                                  data: _notifications[notificationIndex],
                                  onTap: () => _handleNotificationTap(
                                      _notifications[notificationIndex]),
                                ),
                              );
                            },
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
      itemCount: 6,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (_, __) => const SurfaceCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ShimmerLoader(width: 140, height: 16),
            SizedBox(height: 12),
            ShimmerLoader(height: 12),
            SizedBox(height: 6),
            ShimmerLoader(width: 200, height: 12),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    final error = _error;
    final hasError = error != null;
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: hasError ? AppTheme.errorLight : AppTheme.primarySoft,
              shape: BoxShape.circle,
            ),
            child: Icon(
              hasError
                  ? Icons.error_outline_rounded
                  : Icons.notifications_none_rounded,
              size: 64,
              color: hasError ? AppTheme.error : AppTheme.primary,
            ),
          ),
          const SizedBox(height: 24),
          Text(
            hasError ? 'Unable to load notifications' : 'Stay tuned!',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
          ),
          const SizedBox(height: 8),
          Text(
            error ?? 'You have no new notifications.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppTheme.muted),
          ),
          const SizedBox(height: 32),
          ElevatedButton(
            onPressed: _loadAll,
            child: const Text('Refresh'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleNotificationTap(Map<String, dynamic> notification) async {
    if (notification['unread'] == true) {
      setState(() {
        notification['unread'] = false;
      });
      context.read<PassengerBadgeStore>().decrementUnreadNotifications();
      final auth = context.read<AuthStore>();
      if (auth.token != null) {
        try {
          final api = _apiClient(auth.token!);
          await api.post('/notifications/${notification["id"]}/read', {});
        } catch (_) {}
      }
    }
  }

  void _showNotificationSettings(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.7,
        maxChildSize: 0.9,
        minChildSize: 0.5,
        expand: false,
        builder: (context, scrollController) {
          return StatefulBuilder(
            builder: (context, setModalState) {
              return Column(
                children: [
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      'Notification Preferences',
                      style:
                          TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                      children: [
                        _SectionHeader(title: 'App Categories'),
                        _SettingsList(
                          options: _categorySettings,
                          section: 'categories',
                          updatingKey: _updatingPreferenceKey,
                          onToggle: (s, id, val) async {
                            await _togglePreference(s, id, val);
                            setModalState(() {});
                          },
                        ),
                        const SizedBox(height: 24),
                        _SectionHeader(title: 'Delivery Methods'),
                        _SettingsList(
                          options: _deliverySettings,
                          section: 'delivery',
                          updatingKey: _updatingPreferenceKey,
                          onToggle: (s, id, val) async {
                            await _togglePreference(s, id, val);
                            setModalState(() {});
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader({required this.title});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12, left: 4),
      child: Text(
        title.toUpperCase(),
        style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 12,
            color: AppTheme.muted,
            letterSpacing: 1.1),
      ),
    );
  }
}

class _SettingsList extends StatelessWidget {
  final List<Map<String, dynamic>> options;
  final String section;
  final String? updatingKey;
  final void Function(String, String, bool) onToggle;

  const _SettingsList({
    required this.options,
    required this.section,
    required this.updatingKey,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (int i = 0; i < options.length; i++) ...[
            _ModernSettingTile(
              option: options[i],
              updating: updatingKey == '$section:${options[i]['id']}',
              onToggle: (val) =>
                  onToggle(section, options[i]['id'].toString(), val),
            ),
            if (i != options.length - 1)
              const Divider(height: 0, indent: 20, endIndent: 20),
          ],
        ],
      ),
    );
  }
}

class _ModernSettingTile extends StatelessWidget {
  final Map<String, dynamic> option;
  final bool updating;
  final ValueChanged<bool> onToggle;

  const _ModernSettingTile({
    required this.option,
    required this.updating,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = option['enabled'] == true;
    return ListTile(
      title: Text(option['title']?.toString() ?? '',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
      subtitle: option['description'] != null
          ? Text(option['description'], style: const TextStyle(fontSize: 12))
          : null,
      trailing: Switch.adaptive(
        value: enabled,
        activeThumbColor: AppTheme.primary,
        onChanged: updating ? null : onToggle,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    );
  }
}

class _NotificationCard extends StatelessWidget {
  final Map<String, dynamic> data;
  final VoidCallback onTap;
  const _NotificationCard({required this.data, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final unread = data['unread'] == true;
    final iconName = data['icon']?.toString() ?? 'updates';
    final iconData = _iconFor(iconName);
    final timestamp = data['timestamp']?.toString();
    final timeLabel = _relativeTime(timestamp);
    final title = (data['title'] ?? '').toString();
    final body = (data['body'] ?? data['message'] ?? '').toString();

    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      color: Colors.white,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: (unread ? AppTheme.primary : AppTheme.muted)
                  .withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(iconData,
                color: unread ? AppTheme.primary : AppTheme.muted, size: 24),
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
                        title,
                        style: TextStyle(
                          fontWeight:
                              unread ? FontWeight.w800 : FontWeight.w700,
                          fontSize: 16,
                          color:
                              unread ? AppTheme.text : AppTheme.textSecondary,
                        ),
                      ),
                    ),
                    if (unread)
                      Container(
                        width: 8,
                        height: 8,
                        margin: const EdgeInsets.only(left: 8),
                        decoration: const BoxDecoration(
                            color: AppTheme.accent, shape: BoxShape.circle),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  body,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: unread ? AppTheme.textSecondary : AppTheme.muted,
                    fontSize: 14,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  timeLabel,
                  style: const TextStyle(
                      color: AppTheme.muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

IconData _iconFor(String name) {
  switch (name.toLowerCase()) {
    case 'ride':
    case 'trip':
      return Icons.local_shipping_rounded;
    case 'wallet':
    case 'payment':
    case 'promo':
    case 'offer':
      return Icons.account_balance_wallet_rounded;
    case 'gift':
      return Icons.card_giftcard_rounded;
    case 'safety':
    case 'security':
      return Icons.health_and_safety_rounded;
    case 'system':
    case 'updates':
      return Icons.info_rounded;
    default:
      return Icons.notifications_rounded;
  }
}

String _relativeTime(String? iso) {
  if (iso == null) return '';
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return '';
  final diff = DateTime.now().difference(parsed);
  if (diff.inMinutes < 60) {
    final minutes = diff.inMinutes.clamp(1, 59);
    return '$minutes ${minutes == 1 ? 'min' : 'mins'} ago';
  }
  if (diff.inHours < 24) {
    final hours = diff.inHours;
    return '$hours ${hours == 1 ? 'hour' : 'hours'} ago';
  }
  final days = diff.inDays;
  if (days < 7) {
    return '$days ${days == 1 ? 'day' : 'days'} ago';
  }
  return '${parsed.day}/${parsed.month}/${parsed.year}';
}
