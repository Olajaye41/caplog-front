import 'package:core/auth_store.dart';
import 'package:core/theme.dart';
import 'package:core/utils/safe_map.dart';
import 'package:core/app_update/ota_update_info_widget.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api_config.dart';
import 'package:core/ui_primitives.dart';

class PassengerMenuScreen extends StatelessWidget {
  const PassengerMenuScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthStore>();
    final user = auth.user ?? {};
    final profile = safeMap(user['profile']);
    final avatarUrl = _resolveAvatarUrl({...user, ...profile});
    final fullName = profile['full_name']?.toString().trim().isNotEmpty == true
        ? profile['full_name'].toString()
        : (user['name']?.toString() ?? 'Passenger');
    final phone = profile['phone']?.toString() ?? 'No phone on file';
    final email = (user['email'] ?? '').toString();

    return ResponsiveScaffold(
      body: Column(
        children: [
          PremiumHeader(
            title: 'Menu',
            subtitle: 'Manage your settings and delivery activity',
            onBack: () => Navigator.pop(context),
            bottom: _ProfileSummary(
              name: fullName,
              phone: phone,
              email: email,
              avatarUrl: avatarUrl,
              onSettings: () => Navigator.pushNamed(context, '/edit-profile'),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
              children: [
                _Section(
                  title: 'Account Settings',
                  tiles: [
                    _MenuTile(
                      icon: Icons.person_rounded,
                      title: 'Edit Profile',
                      subtitle: 'Update your personal information',
                      onTap: () =>
                          Navigator.pushNamed(context, '/edit-profile'),
                    ),
                    _MenuTile(
                      icon: Icons.credit_card_rounded,
                      title: 'Payment Methods',
                      subtitle: 'Manage your payment options',
                      onTap: () => Navigator.pushNamed(context, '/payments'),
                    ),
                    _MenuTile(
                      icon: Icons.place_rounded,
                      title: 'Saved Places',
                      subtitle: 'Home, Work, and other favorites',
                      onTap: () => Navigator.pushNamed(context, '/saved'),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                _Section(
                  title: 'Activity',
                  tiles: [
                    _MenuTile(
                      icon: Icons.history_rounded,
                      title: 'Delivery History',
                      subtitle: 'View all your past deliveries',
                      onTap: () => Navigator.pushNamed(context, '/history'),
                    ),
                    _MenuTile(
                      icon: Icons.notifications_active_rounded,
                      title: 'Notifications',
                      subtitle: 'Manage preferences',
                      onTap: () =>
                          Navigator.pushNamed(context, '/notifications'),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                _Section(
                  title: 'Marketplace',
                  tiles: [
                    _MenuTile(
                      icon: Icons.receipt_long_rounded,
                      title: 'Order History',
                      subtitle: 'View all your marketplace orders',
                      onTap: () => Navigator.pushNamed(
                        context,
                        '/history',
                        arguments: {'tab': 'orders'},
                      ),
                    ),
                    _MenuTile(
                      icon: Icons.storefront_rounded,
                      title: 'Browse Marketplace',
                      subtitle: 'Explore local merchants near you',
                      onTap: () => Navigator.pushNamed(context, '/merchants'),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                _Section(
                  title: 'Support & Legal',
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
                      subtitle: 'Get help with your deliveries',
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
                if (auth.isLoggedIn)
                  OutlinedButton.icon(
                    onPressed: () {
                      context.read<AuthStore>().logout();
                      Navigator.pushNamedAndRemoveUntil(
                          context, '/login', (route) => false);
                    },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.redAccent,
                      side: const BorderSide(color: Colors.redAccent, width: 1.5),
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppTheme.rMd)),
                    ),
                    icon: const Icon(Icons.logout_rounded),
                    label: const Text('Log Out'),
                  )
                else
                  ElevatedButton.icon(
                    onPressed: () => Navigator.pushNamedAndRemoveUntil(
                        context, '/login', (route) => false),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppTheme.rMd)),
                    ),
                    icon: const Icon(Icons.login_rounded),
                    label: const Text('Sign In'),
                  ),
                const SizedBox(height: 16),
                const Center(
                  child: OtaUpdateInfoWidget(
                    appName: 'Caplog Deliveries',
                    fallbackVersion: 'v1.1.7',
                    appKey: 'passenger',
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

class _ProfileSummary extends StatelessWidget {
  final String name;
  final String phone;
  final String email;
  final String? avatarUrl;
  final VoidCallback onSettings;

  const _ProfileSummary({
    required this.name,
    required this.phone,
    required this.email,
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
      child: Row(
        children: [
          Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                  color: Colors.white.withValues(alpha: 0.2), width: 2),
            ),
            child: CircleAvatar(
              radius: 34,
              backgroundColor: AppTheme.primary.withValues(alpha: 0.3),
              backgroundImage:
                  avatarUrl != null ? NetworkImage(avatarUrl!) : null,
              child: avatarUrl == null
                  ? Text(
                      name.isNotEmpty ? name[0].toUpperCase() : '?',
                      style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 24,
                          color: Colors.white),
                    )
                  : null,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 19,
                      color: Colors.white,
                      letterSpacing: -0.5),
                ),
                const SizedBox(height: 8),
                _Badge(icon: Icons.phone_rounded, label: phone),
              ],
            ),
          ),
          IconButton(
            onPressed: onSettings,
            icon: const Icon(Icons.settings_outlined,
                color: Colors.white, size: 22),
            style: IconButton.styleFrom(
              backgroundColor: Colors.white.withValues(alpha: 0.1),
              padding: const EdgeInsets.all(10),
            ),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final IconData icon;
  final String label;
  const _Badge({required this.icon, required this.label});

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
          Icon(icon, size: 14, color: AppTheme.accent),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(
                color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800),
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
            style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 12,
                color: AppTheme.muted,
                letterSpacing: 1.2),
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
    const color = AppTheme.primary;
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: color, size: 22),
      ),
      title: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(color: AppTheme.muted, fontSize: 12),
      ),
      trailing: const Icon(Icons.arrow_forward_ios_rounded,
          size: 14, color: AppTheme.border),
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
    if (_shouldRewriteHost(uri.host, api.host) || uri.scheme != api.scheme) {
      return _replaceHost(uri, _apiHost());
    }
    if (uri.path.startsWith('/storage/')) {
      return '${_apiHost()}/media/${uri.path.substring('/storage/'.length)}';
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
