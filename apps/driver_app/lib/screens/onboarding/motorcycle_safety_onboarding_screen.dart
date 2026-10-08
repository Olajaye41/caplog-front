import 'package:core/auth_store.dart';
import 'package:core/api_service.dart';
import 'package:core/user_message.dart';
import 'package:core/theme.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/ui_primitives.dart';

class MotorcycleSafetyOnboardingScreen extends StatefulWidget {
  const MotorcycleSafetyOnboardingScreen({super.key});

  @override
  State<MotorcycleSafetyOnboardingScreen> createState() =>
      _MotorcycleSafetyOnboardingScreenState();
}

class _MotorcycleSafetyOnboardingScreenState
    extends State<MotorcycleSafetyOnboardingScreen> {
  int? _q1;
  int? _q2;
  bool _submitting = false;
  String? _error;

  bool get _allCorrect => _q1 == 0 && _q2 == 1;

  Future<void> _submit() async {
    if (!_allCorrect) return;

    final authStore = context.read<AuthStore>();
    final token = authStore.token;
    if (token == null) return;

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final api = ApiService(token: token);
      await api.post('driver/onboarding/safety-complete', {
        'accepted': true,
        'version': 1,
      });

      await authStore.refreshProfile(baseUrl: ApiService.baseUrl);

      if (!mounted) return;
      Navigator.of(context).pushReplacementNamed('/onboarding/review');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = userMessage(e));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ResponsiveScaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(
        title: const Text('Safety guidelines'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Ride safe, deliver safe',
                style: theme.textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                'Please read these rules carefully before going online as a delivery rider.',
                style:
                    theme.textTheme.bodyMedium?.copyWith(color: AppTheme.muted),
              ),
              const SizedBox(height: 16),
              Card(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.rLg),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: const [
                      _SafetyItem(
                        title: 'Always wear a helmet',
                        body:
                            'You must wear a certified helmet on every delivery, from the moment you move the bike until you park.',
                      ),
                      SizedBox(height: 12),
                      _SafetyItem(
                        title: 'Secure all deliveries',
                        body:
                            'Use a proper delivery box or bag. Make sure items are strapped properly so they don\'t affect your balance.',
                      ),
                      SizedBox(height: 12),
                      _SafetyItem(
                        title: 'No phone use while moving',
                        body:
                            'Only interact with your phone when parked in a safe place. Never text or hold your phone while riding.',
                      ),
                      SizedBox(height: 12),
                      _SafetyItem(
                        title: 'Adjust speed to road & weather',
                        body:
                            'Slow down on bad roads, at night, or in rain. If conditions are unsafe, you may decline or end a delivery after informing support.',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Quick check',
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              if (_error != null) ...[
                Text(
                  _error!,
                  style: const TextStyle(color: Colors.red, fontSize: 13),
                ),
                const SizedBox(height: 8),
              ],
              // Q1
              Card(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.rMd),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '1. When should you wear your helmet?',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      RadioGroup<int>(
                        groupValue: _q1,
                        onChanged: (value) => setState(() => _q1 = value),
                        child: Column(
                          children: [
                            RadioListTile<int>(
                              value: 0,
                              title: const Text(
                                  'On every delivery, from start to finish.'),
                            ),
                            RadioListTile<int>(
                              value: 1,
                              title: const Text(
                                  'Only on long rides or when traffic is heavy.'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              // Q2 (no passenger question, focused on delivery & speed)
              Card(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.rMd),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '2. It starts raining heavily during a delivery. What should you do?',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      RadioGroup<int>(
                        groupValue: _q2,
                        onChanged: (value) => setState(() => _q2 = value),
                        child: Column(
                          children: [
                            RadioListTile<int>(
                              value: 0,
                              title: const Text(
                                  'Maintain the same speed so the order is not delayed.'),
                            ),
                            RadioListTile<int>(
                              value: 1,
                              title: const Text(
                                  'Slow down and prioritise safety. If it is unsafe, park and contact support.'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _allCorrect && !_submitting ? _submit : null,
                  child: _submitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('I understand & accept'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SafetyItem extends StatelessWidget {
  final String title;
  final String body;
  const _SafetyItem({required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.check_circle, size: 18, color: AppTheme.accent),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(
                body,
                style: const TextStyle(
                  color: AppTheme.muted,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
