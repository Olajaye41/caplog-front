import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/auth_store.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:google_fonts/google_fonts.dart';

class MerchantSettingsScreen extends StatelessWidget {
  const MerchantSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthStore>();
    final user = auth.user;
    final name = user?['name'] ?? 'Merchant';
    final email = user?['email'] ?? '';

    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: Column(
        children: [
          PremiumHeader(
            title: 'Settings',
            subtitle: 'Account and application preferences',
            onBack: () => Navigator.pop(context),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SlideUpItem(
                    index: 0,
                    child: SurfaceCard(
                      padding: const EdgeInsets.all(20),
                      child: Row(
                        children: [
                          Container(
                            width: 60,
                            height: 60,
                            decoration: BoxDecoration(
                              color: AppTheme.primarySoft,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.person_rounded,
                                color: AppTheme.primary, size: 32),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  name,
                                  style: GoogleFonts.inter(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 18,
                                      letterSpacing: -0.5),
                                ),
                                if (email.isNotEmpty)
                                  Text(
                                    email,
                                    style: const TextStyle(
                                        color: AppTheme.muted, fontSize: 13),
                                  ),
                              ],
                            ),
                          ),
                          IconButton.filledTonal(
                            onPressed: () {},
                            icon: const Icon(Icons.edit_rounded, size: 18),
                            style: IconButton.styleFrom(
                              backgroundColor: AppTheme.surfaceVariant,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),
                  _SectionHeader(title: 'Account'),
                  SlideUpItem(
                    index: 1,
                    child: SurfaceCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          _SettingsTile(
                            icon: Icons.business_rounded,
                            title: 'Business Information',
                            onTap: () => Navigator.pushNamed(
                                context, '/settings/business'),
                          ),
                          const Divider(height: 1, indent: 56),
                          _SettingsTile(
                            icon: Icons.account_balance_rounded,
                            title: 'Payout Settings',
                            onTap: () => Navigator.pushNamed(
                                context, '/settings/payout'),
                          ),
                          const Divider(height: 1, indent: 56),
                          _SettingsTile(
                            icon: Icons.history_rounded,
                            title: 'Order History',
                            onTap: () =>
                                Navigator.pushNamed(context, '/order-history'),
                          ),
                          const Divider(height: 1, indent: 56),
                          _SettingsTile(
                            icon: Icons.notifications_active_rounded,
                            title: 'Push Notifications',
                            onTap: () {},
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  _SectionHeader(title: 'Support'),
                  SlideUpItem(
                    index: 2,
                    child: SurfaceCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          _SettingsTile(
                            icon: Icons.help_center_rounded,
                            title: 'Help & Support',
                            onTap: () => Navigator.pushNamed(context, '/help'),
                          ),
                          const Divider(height: 1, indent: 56),
                          _SettingsTile(
                            icon: Icons.description_rounded,
                            title: 'Terms of Service',
                            onTap: () => Navigator.pushNamed(context, '/terms'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 48),
                  SlideUpItem(
                    index: 3,
                    child: ElevatedButton.icon(
                      onPressed: () async {
                        await auth.logout();
                        if (context.mounted) {
                          Navigator.pushNamedAndRemoveUntil(
                              context, '/login', (route) => false);
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.error.withOpacity(0.1),
                        foregroundColor: AppTheme.error,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      icon: const Icon(Icons.logout_rounded),
                      label: const Text('Logout Account',
                          style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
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

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader({required this.title});
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
      child: Text(
        title.toUpperCase(),
        style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: AppTheme.muted,
            letterSpacing: 1.1),
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  const _SettingsTile(
      {required this.icon, required this.title, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: Icon(icon, color: AppTheme.primary, size: 22),
      title: Text(title,
          style: GoogleFonts.inter(fontWeight: FontWeight.w600, fontSize: 15)),
      trailing: const Icon(Icons.chevron_right_rounded,
          color: AppTheme.muted, size: 20),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
    );
  }
}
