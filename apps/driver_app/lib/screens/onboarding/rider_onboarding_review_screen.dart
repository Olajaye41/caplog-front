import 'package:core/auth_store.dart';
import 'package:core/api_service.dart';
import 'package:core/user_message.dart';
import 'package:core/theme.dart';
import 'package:core/utils/safe_map.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/ui_primitives.dart';

class RiderOnboardingReviewScreen extends StatefulWidget {
  const RiderOnboardingReviewScreen({super.key});

  @override
  State<RiderOnboardingReviewScreen> createState() =>
      _RiderOnboardingReviewScreenState();
}

class _RiderOnboardingReviewScreenState
    extends State<RiderOnboardingReviewScreen> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic>? _rider;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final token = context.read<AuthStore>().token;
    if (token == null) {
      setState(() {
        _loading = false;
        _error = 'Not authenticated';
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final api = ApiService(token: token);
      final res = await api.get('driver/onboarding/status');
      if (!mounted) return;
      setState(() {
        final riderData = res['driver'];
        _rider = riderData is Map ? safeMap(riderData) : null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = userMessage(e, fallback: 'Unable to load onboarding review right now.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final status =
        (_rider?['onboarding_status'] ?? 'pending_review') as String;

    final approved = status == 'approved' || status == 'completed';
    final rejected = status == 'rejected';
    final stage = _stageIndex(status, approved: approved, rejected: rejected);

    return ResponsiveScaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(
        title: const Text('Account review'),
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      approved
                          ? 'You’re approved!'
                          : rejected
                              ? 'Account review result'
                              : 'We’re reviewing your account',
                      style: theme.textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      approved
                          ? 'You can now go online and start taking delivery requests.'
                          : rejected
                              ? 'Some of your information was not approved. Check your email or support messages for details.'
                              : 'We’re checking your details. This usually takes a short time.',
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: AppTheme.muted),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFBEAE8),
                          borderRadius: BorderRadius.circular(AppTheme.rMd),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.error_outline,
                                size: 18, color: Color(0xFFB3261E)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _error == 'Not authenticated'
                                    ? 'Sign in again to see your review status.'
                                    : _error!,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                    color: const Color(0xFFB3261E)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                    Card(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppTheme.rLg),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            _statusRow('Profile', complete: stage > 0),
                            const SizedBox(height: 8),
                            _statusRow('Motorcycle details',
                                complete: stage > 1),
                            const SizedBox(height: 8),
                            _statusRow('Documents', complete: stage > 2),
                            const SizedBox(height: 8),
                            _statusRow('Payout setup', complete: stage > 3),
                            const SizedBox(height: 8),
                            _statusRow('Safety training', complete: stage > 4),
                            const Divider(height: 24),
                            _statusRow(
                              'Review status',
                              label: approved
                                  ? 'Approved'
                                  : rejected
                                      ? 'Rejected'
                                      : 'Pending',
                              color: approved
                                  ? Colors.green
                                  : rejected
                                      ? Colors.red
                                      : AppTheme.muted,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (!approved) ...[
                      Center(
                        child: TextButton(
                          onPressed: () =>
                              Navigator.pushNamed(context, '/help'),
                          child: const Text('Need help? Contact support'),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _load,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Refresh status'),
                        ),
                      ),
                    ] else ...[
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: () {
                            Navigator.of(context)
                                .pushReplacementNamed('/dashboard');
                          },
                          child: const Text("Let's go online now"),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
      ),
    );
  }

  static const _stageOrder = [
    'pending_profile',
    'pending_vehicle',
    'pending_documents',
    'pending_payout',
    'pending_safety',
    'pending_review',
  ];

  int _stageIndex(String status, {required bool approved, required bool rejected}) {
    if (approved || rejected) return _stageOrder.length;
    final i = _stageOrder.indexOf(status);
    return i == -1 ? 0 : i;
  }

  Widget _statusRow(
    String title, {
    bool complete = false,
    String? label,
    Color? color,
  }) {
    final effectiveLabel = label ?? (complete ? 'Complete' : 'Pending');
    final effectiveColor = color ?? (complete ? Colors.green : AppTheme.muted);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(title,
            style: const TextStyle(
              fontWeight: FontWeight.w500,
            )),
        Row(
          children: [
            Icon(
              complete ? Icons.check_circle : Icons.radio_button_unchecked,
              size: 18,
              color: effectiveColor,
            ),
            const SizedBox(width: 6),
            Text(
              effectiveLabel,
              style: TextStyle(
                color: effectiveColor,
                fontSize: 13,
              ),
            )
          ],
        ),
      ],
    );
  }
}
