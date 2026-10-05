import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/user_message.dart';
import 'package:core/app_update/ota_update_info_widget.dart';
import 'package:google_fonts/google_fonts.dart';
import '../api_config.dart';

class MerchantSettingsScreen extends StatefulWidget {
  const MerchantSettingsScreen({super.key});

  @override
  State<MerchantSettingsScreen> createState() => _MerchantSettingsScreenState();
}

class _MerchantSettingsScreenState extends State<MerchantSettingsScreen> {
  static const _pushPrefKey = 'merchant_push_notifications_enabled';
  bool _pushNotificationsEnabled = true;
  // null = not yet loaded from server
  bool? _manualAcceptanceMode;
  bool _savingAcceptanceMode = false;

  @override
  void initState() {
    super.initState();
    _loadPushPreference();
    _loadAcceptanceMode();
  }

  Future<void> _loadPushPreference() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _pushNotificationsEnabled = prefs.getBool(_pushPrefKey) ?? true;
    });
  }

  Future<void> _togglePushPreference(bool enabled) async {
    setState(() => _pushNotificationsEnabled = enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_pushPrefKey, enabled);
  }

  Future<void> _loadAcceptanceMode() async {
    try {
      final token = context.read<AuthStore>().token;
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      final res = await api.get('/merchant/profile');
      if (!mounted) return;
      final mode = res['merchant']?['order_acceptance_mode']?.toString() ?? 'auto';
      setState(() => _manualAcceptanceMode = mode == 'manual');
    } catch (_) {}
  }

  Future<void> _setAcceptanceMode(bool manual) async {
    setState(() { _savingAcceptanceMode = true; _manualAcceptanceMode = manual; });
    try {
      final token = context.read<AuthStore>().token;
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      await api.post('/merchant/settings/acceptance', {
        'order_acceptance_mode': manual ? 'manual' : 'auto',
      });
    } catch (e) {
      // Revert on failure
      if (mounted) {
        setState(() => _manualAcceptanceMode = !manual);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(userMessage(e, fallback: 'Unable to update setting.')),
        ));
      }
    } finally {
      if (mounted) setState(() => _savingAcceptanceMode = false);
    }
  }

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
            onBack: Navigator.canPop(context) ? () => Navigator.maybePop(context) : null,
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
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
                            decoration: const BoxDecoration(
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
                            onPressed: () => Navigator.pushNamed(
                                context, '/settings/business'),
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
                  const _SectionHeader(title: 'Account'),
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
                          SwitchListTile.adaptive(
                            value: _pushNotificationsEnabled,
                            onChanged: _togglePushPreference,
                            activeTrackColor: AppTheme.primary,
                            secondary: const Icon(
                                Icons.notifications_active_rounded,
                                color: AppTheme.primary, size: 22),
                            title: Text('Push Notifications',
                                style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w600, fontSize: 15)),
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 0),
                          ),
                          const Divider(height: 1, indent: 56),
                          SwitchListTile.adaptive(
                            value: _manualAcceptanceMode ?? false,
                            onChanged: _manualAcceptanceMode == null || _savingAcceptanceMode
                                ? null
                                : _setAcceptanceMode,
                            activeTrackColor: AppTheme.primary,
                            secondary: Icon(
                              Icons.task_alt_rounded,
                              color: (_manualAcceptanceMode ?? false)
                                  ? AppTheme.primary
                                  : AppTheme.muted,
                              size: 22,
                            ),
                            title: Text('Require Order Acceptance',
                                style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w600, fontSize: 15)),
                            subtitle: Text(
                              (_manualAcceptanceMode ?? false)
                                  ? 'You must accept each order before the customer is asked to pay'
                                  : 'Customers pay immediately; you confirm prep time afterward',
                              style: GoogleFonts.inter(
                                  fontSize: 12, color: AppTheme.muted),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 4),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  const _SectionHeader(title: 'Support'),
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
                            title: 'Terms & Privacy',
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
                        backgroundColor: AppTheme.error.withValues(alpha: 0.1),
                        foregroundColor: AppTheme.error,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      icon: const Icon(Icons.logout_rounded),
                      label: const Text('Logout Account',
                          style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Center(
                    child: OtaUpdateInfoWidget(
                      appName: 'Caplog Merchant',
                      fallbackVersion: 'v1.0.3',
                      appKey: 'merchant',
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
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
