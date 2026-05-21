import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/services/polling.dart';
import 'package:google_fonts/google_fonts.dart';
import '../api_config.dart';

class MerchantOnboardingReviewScreen extends StatefulWidget {
  const MerchantOnboardingReviewScreen({super.key});

  @override
  State<MerchantOnboardingReviewScreen> createState() => _MerchantOnboardingReviewScreenState();
}

class _MerchantOnboardingReviewScreenState extends State<MerchantOnboardingReviewScreen> {
  late Poller<Map<String, dynamic>> _poller;
  String _status = 'under_review';

  @override
  void initState() {
    super.initState();
    final token = context.read<AuthStore>().token;
    _poller = Poller(
      fn: () async {
        final api = ApiClient(baseUrl: apiBase, authToken: token);
        return await api.get('/merchant/onboarding/status');
      },
      onData: (data) async {
        if (!mounted) return;
        setState(() => _status = data['status'] ?? 'under_review');
        if (_status == 'approved') {
          _poller.stop();
          // Refresh profile so authStore has the merchant record
          await context.read<AuthStore>().refreshProfile(baseUrl: apiBase);
          if (!mounted) return;
          Navigator.pushNamedAndRemoveUntil(context, '/dashboard', (route) => false);
        }
      },
    );
    _poller.start(runImmediately: true);
  }

  @override
  void dispose() {
    _poller.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: Column(
        children: [
          const PremiumHeader(
            title: 'Under Review',
            subtitle: 'We are verifying your business account',
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(40),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  BounceIn(
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        PulsingDot(color: AppTheme.primary, size: 120),
                        Container(
                          padding: const EdgeInsets.all(32),
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            boxShadow: AppTheme.shadowLg,
                          ),
                          child: const Icon(Icons.verified_user_rounded, size: 64, color: AppTheme.primary),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 48),
                  Text(
                    'Verification in Progress',
                    style: GoogleFonts.inter(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.5),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Our team is reviewing your business details and bank information. You will be redirected automatically once approved.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppTheme.muted, height: 1.5, fontSize: 15),
                  ),
                  const SizedBox(height: 60),
                  ShimmerLoader(width: 200, height: 4, radius: 2),
                  const SizedBox(height: 12),
                  const Text(
                    'Checking status...',
                    style: TextStyle(color: AppTheme.muted, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () => context.read<AuthStore>().logout().then((_) => Navigator.pushNamedAndRemoveUntil(context, '/login', (route) => false)),
                    icon: const Icon(Icons.logout_rounded, size: 18),
                    label: const Text('Log Out'),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
