import 'package:core/auth_store.dart';
import 'package:core/api_service.dart';
import 'package:core/user_message.dart';
import 'package:core/theme.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/ui_primitives.dart';

class MotorcycleDetailsScreen extends StatefulWidget {
  const MotorcycleDetailsScreen({super.key});

  @override
  State<MotorcycleDetailsScreen> createState() =>
      _MotorcycleDetailsScreenState();
}

class _MotorcycleDetailsScreenState extends State<MotorcycleDetailsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _makeCtrl = TextEditingController();
  final _modelCtrl = TextEditingController();
  final _yearCtrl = TextEditingController();
  final _colorCtrl = TextEditingController();
  final _plateCtrl = TextEditingController();
  final _regCtrl = TextEditingController();
  final _engineCtrl = TextEditingController();

  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _makeCtrl.dispose();
    _modelCtrl.dispose();
    _yearCtrl.dispose();
    _colorCtrl.dispose();
    _plateCtrl.dispose();
    _regCtrl.dispose();
    _engineCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final authStore = context.read<AuthStore>();
    final token = authStore.token;
    if (token == null) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final api = ApiService(token: token);
      await api.post('driver/onboarding/vehicle', {
        'type': 'motorcycle',
        'make': _makeCtrl.text.trim(),
        'model': _modelCtrl.text.trim(),
        'year': _yearCtrl.text.trim(),
        'color': _colorCtrl.text.trim(),
        'plate_number': _plateCtrl.text.trim(),
        'registration_number': _regCtrl.text.trim(),
        'engine_capacity': int.tryParse(_engineCtrl.text.trim()),
      });

      await authStore.refreshProfile(baseUrl: ApiService.baseUrl);

      if (!mounted) return;
      Navigator.of(context).pushReplacementNamed('/onboarding/documents');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = userMessage(e);
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ResponsiveScaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(
        title: const Text('Your motorcycle'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Motorcycle details',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'We’ll use this to verify your bike and show it in deliveries.',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: AppTheme.muted),
                ),
                const SizedBox(height: 16),
                if (_error != null) ...[
                  Text(_error!,
                      style: const TextStyle(color: Colors.red, fontSize: 13)),
                  const SizedBox(height: 12),
                ],
                Card(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.rLg),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      children: [
                        TextFormField(
                          controller: _makeCtrl,
                          decoration:
                              const InputDecoration(labelText: 'Brand / Make'),
                          validator: (v) => v == null || v.trim().isEmpty
                              ? 'Enter bike brand'
                              : null,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _modelCtrl,
                          decoration: const InputDecoration(labelText: 'Model'),
                          validator: (v) => v == null || v.trim().isEmpty
                              ? 'Enter model'
                              : null,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _yearCtrl,
                          decoration: const InputDecoration(labelText: 'Year'),
                          keyboardType: TextInputType.number,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _colorCtrl,
                          decoration: const InputDecoration(labelText: 'Color'),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _plateCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Plate number',
                          ),
                          validator: (v) => v == null || v.trim().isEmpty
                              ? 'Enter plate number'
                              : null,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _regCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Registration number (optional)',
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _engineCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Engine capacity (cc)',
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
                    onPressed: _loading ? null : _submit,
                    child: _loading
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Save & continue'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
