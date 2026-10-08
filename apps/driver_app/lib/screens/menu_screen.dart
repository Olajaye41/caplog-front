import 'package:core/auth_store.dart';
import 'package:core/api_client.dart';
import 'package:core/user_message.dart';
import 'package:core/theme.dart';
import 'package:core/utils/safe_map.dart';
import 'package:core/app_update/ota_update_info_widget.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api_config.dart';
import 'package:core/ui_primitives.dart';
class RiderMenuScreen extends StatefulWidget {
  const RiderMenuScreen({super.key});

  @override
  State<RiderMenuScreen> createState() => _RiderMenuScreenState();
}

class _RiderMenuScreenState extends State<RiderMenuScreen> {
  int? _totalTrips;
  bool _loadingTrips = false;
  String? _tripsError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadTrips());
  }

  Future<void> _loadTrips() async {
    if (!mounted) return;
    setState(() {
      _loadingTrips = true;
      _tripsError = null;
    });

    final auth = context.read<AuthStore>();
    final token = auth.token;
    if (token == null) {
      if (!mounted) return;
      setState(() => _loadingTrips = false);
      return;
    }

    final api = ApiClient(baseUrl: apiBase, authToken: token);
    try {
      final res = await api.get('/driver/trips');
      if (!mounted) return;
      final rides = safeMap(res)['rides'];
      if (rides is List) {
        final completed = rides
            .whereType<Map>()
            .map(safeMap)
            .where((ride) => (ride['status'] ?? '').toString() == 'completed')
            .length;
        setState(() {
          _totalTrips = completed;
          _loadingTrips = false;
        });
        return;
      }
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _tripsError = userMessage(err, fallback: 'Unable to load trip summary right now.');
        _loadingTrips = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthStore>();
    final user = auth.user ?? {};
    final profile = safeMap(user['profile']);
    final avatarUrl = _resolveAvatarUrl({...user, ...profile});
    final rider = safeMap(user['driver']);
    final vehicles = (rider['vehicles'] as List?) ?? const [];
    final vehicle = vehicles.isNotEmpty ? safeMap(vehicles.first) : <String, dynamic>{};

    final rating = (rider['rating'] is num && (rider['rating'] as num) > 0)
        ? (rider['rating'] as num).toStringAsFixed(1)
        : 'New';
    final trips = (_totalTrips ?? _readInt(rider['trips_count']) ?? 0).toString();

    return ResponsiveScaffold(
      body: Column(
        children: [
          PremiumHeader(
            title: 'Menu',
            subtitle: 'Manage your account and view activity',
            onBack: () => Navigator.pop(context),
            bottom: _ProfileSummary(
              name: profile['full_name']?.toString() ?? user['name']?.toString() ?? 'Rider',
              rating: rating,
              trips: trips,
              avatarUrl: avatarUrl,
              onSettings: () => Navigator.pushNamed(context, '/edit-profile'),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
              children: [
                if (_loadingTrips)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 16),
                    child: ShimmerLoader(height: 2, radius: 1),
                  )
                else if (_tripsError != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      'Deliveries update failed: $_tripsError',
                      style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                    ),
                  ),
                
                if (vehicle.isNotEmpty) ...[
                  _Section(
                    title: 'Current Vehicle',
                    tiles: [
                      _MenuTile(
                        icon: Icons.directions_car_filled_rounded,
                        title: '${vehicle['make'] ?? ''} ${vehicle['model'] ?? ''}'.trim(),
                        subtitle: vehicle['plate_number']?.toString() ?? 'No plate info',
                        onTap: () => Navigator.pushNamed(context, '/vehicle-info'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                ],

                _Section(
                  title: 'Account Settings',
                  tiles: [
                    _MenuTile(
                      icon: Icons.person_rounded,
                      title: 'Edit Profile',
                      subtitle: 'Update your personal information',
                      onTap: () => Navigator.pushNamed(context, '/edit-profile'),
                    ),
                    _MenuTile(
                      icon: Icons.account_balance_wallet_rounded,
                      title: 'Payment Settings',
                      subtitle: 'Bank account and withdrawal',
                      onTap: () => Navigator.pushNamed(context, '/wallet'),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                _Section(
                  title: 'Activity & Performance',
                  tiles: [
                    _MenuTile(
                      icon: Icons.insights_rounded,
                      title: 'Earnings',
                      subtitle: 'View your earnings and statistics',
                      onTap: () => Navigator.pushNamed(context, '/earnings'),
                    ),
                    _MenuTile(
                      icon: Icons.history_rounded,
                      title: 'Delivery History',
                      subtitle: 'View all your completed deliveries',
                      onTap: () => Navigator.pushNamed(context, '/history'),
                    ),
                    _MenuTile(
                      icon: Icons.star_rounded,
                      title: 'Ratings & Reviews',
                      subtitle: 'See customer feedback',
                      onTap: () => Navigator.pushNamed(context, '/ratings'),
                    ),
                    _MenuTile(
                      icon: Icons.notifications_active_rounded,
                      title: 'Notifications',
                      subtitle: 'Manage preferences',
                      onTap: () => Navigator.pushNamed(context, '/notifications'),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                _Section(
                  title: 'Support & Safety',
                  tiles: [
                    _MenuTile(
                      icon: Icons.admin_panel_settings_rounded,
                      title: 'Safety & Security',
                      subtitle: 'Emergency contacts',
                      onTap: () => Navigator.pushNamed(context, '/safety'),
                    ),
                    _MenuTile(
                      icon: Icons.support_agent_rounded,
                      title: 'Help & Support',
                      subtitle: 'Get help with driving',
                      onTap: () => Navigator.pushNamed(context, '/help'),
                    ),
                    _MenuTile(
                      icon: Icons.gavel_rounded,
                      title: 'Terms & Privacy',
                      subtitle: 'Legal information',
                      onTap: () => Navigator.pushNamed(context, '/terms'),
                    ),
                  ],
                ),
                const SizedBox(height: 32),
                OutlinedButton.icon(
                  onPressed: () {
                    context.read<AuthStore>().logout();
                    Navigator.pushNamedAndRemoveUntil(context, '/login', (route) => false);
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.redAccent,
                    side: const BorderSide(color: Colors.redAccent, width: 1.5),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTheme.rMd)),
                  ),
                  icon: const Icon(Icons.logout_rounded),
                  label: const Text('Log Out'),
                ),
                const SizedBox(height: 16),
                const Center(
                  child: OtaUpdateInfoWidget(
                    appName: 'Caplog Rider',
                    fallbackVersion: 'v1.1.6',
                    appKey: 'driver',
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

int? _readInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

class _ProfileSummary extends StatelessWidget {
  final String name;
  final String rating;
  final String trips;
  final String? avatarUrl;
  final VoidCallback onSettings;

  const _ProfileSummary({
    required this.name,
    required this.rating,
    required this.trips,
    required this.avatarUrl,
    required this.onSettings,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white.withValues(alpha: 0.2), width: 2),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.1),
                      blurRadius: 10,
                    ),
                  ],
                ),
                child: CircleAvatar(
                  radius: 36,
                  backgroundColor: AppTheme.primary.withValues(alpha: 0.3),
                  backgroundImage: avatarUrl != null ? NetworkImage(avatarUrl!) : null,
                  child: avatarUrl == null
                      ? Text(
                          name.isNotEmpty ? name[0].toUpperCase() : '?',
                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 26, color: Colors.white),
                        )
                      : null,
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            name,
                            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 20, color: Colors.white, letterSpacing: -0.5),
                          ),
                        ),
                        IconButton(
                          onPressed: onSettings,
                          icon: const Icon(Icons.edit_note_rounded, color: Colors.white, size: 24),
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.white.withValues(alpha: 0.1),
                            padding: const EdgeInsets.all(8),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _Badge(icon: Icons.stars_rounded, label: rating, color: AppTheme.accent),
                        const SizedBox(width: 10),
                        _Badge(icon: Icons.delivery_dining_rounded, label: '$trips deliveries', color: Colors.white),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  const _Badge({required this.icon, required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final List<_MenuTile> tiles;

  const _Section({required this.title, required this.tiles});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 10),
          child: Text(
            title.toUpperCase(),
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: AppTheme.muted, letterSpacing: 1.2),
          ),
        ),
        SurfaceCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (int i = 0; i < tiles.length; i++) ...[
                tiles[i],
                if (i != tiles.length - 1)
                  const Divider(height: 0, indent: 64, endIndent: 16),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _MenuTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _MenuTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppTheme.primary.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: AppTheme.primary, size: 22),
      ),
      title: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(color: AppTheme.muted, fontSize: 12),
      ),
      trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: AppTheme.border),
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    );
  }
}

String? _resolveAvatarUrl(Map<String, dynamic> profile) {
  final raw = profile['avatar_url'] ??
      profile['avatar'] ??
      profile['photo'] ??
      profile['profile_image'] ??
      profile['profile_photo'] ??
      profile['image'];
  final value = raw?.toString().trim();
  if (value == null || value.isEmpty) return null;
  if (value.startsWith('http://') || value.startsWith('https://')) {
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty) return value;
    final api = Uri.parse(apiBase);
    if (uri.path.startsWith('/storage/')) {
      return '${_apiHost()}/media/${uri.path.substring('/storage/'.length)}';
    }
    if (_shouldRewriteHost(uri.host, api.host) || uri.scheme != api.scheme) {
      return _replaceHost(uri, _apiHost());
    }
    return value;
  }
  final base = _apiHost();
  final normalized = _normalizeMediaPath(value);
  if (normalized.startsWith('/')) return '$base$normalized';
  if (normalized.startsWith('storage/')) return '$base/$normalized';
  return '$base/$normalized';
}

bool _isLoopbackHost(String host) {
  final normalized = host.toLowerCase();
  return normalized == 'localhost' ||
      normalized == '127.0.0.1' ||
      normalized == '0.0.0.0';
}

bool _shouldRewriteHost(String host, String apiHost) {
  final normalized = host.toLowerCase();
  final apiNormalized = apiHost.toLowerCase();
  return _isLoopbackHost(host) ||
      normalized == apiNormalized ||
      normalized.endsWith('caplogdeliveries.com');
}

String _normalizeMediaPath(String path) {
  var value = path;
  if (value.startsWith('public/')) {
    value = value.substring('public/'.length);
  }
  if (value.startsWith('storage/app/public/')) {
    value = value.substring('storage/app/public/'.length);
  }
  if (value.startsWith('app/public/')) {
    value = value.substring('app/public/'.length);
  }
  if (value.startsWith('storage/public/')) {
    value = value.substring('storage/public/'.length);
  }
  if (value.startsWith('/storage/')) {
    value = '/media/${value.substring('/storage/'.length)}';
  } else if (value.startsWith('storage/')) {
    value = 'media/${value.substring('storage/'.length)}';
  }
  return value;
}
String _apiHost() {
  final uri = Uri.parse(apiBase);
  final port = uri.hasPort ? ':${uri.port}' : '';
  return '${uri.scheme}://${uri.host}$port';
}

String _replaceHost(Uri uri, String base) {
  final suffix = uri.hasPort ? ':${uri.port}' : '';
  final original = '${uri.scheme}://${uri.host}$suffix';
  return uri.toString().replaceFirst(original, base);
}



