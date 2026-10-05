import 'package:core/api_client.dart';
import 'package:core/logging/flutter_logger.dart';
import 'package:core/social_auth.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/utils/error_message.dart';
import 'package:core/auth_store.dart';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../api_config.dart';

class MerchantRegisterScreen extends StatefulWidget {
  const MerchantRegisterScreen({super.key});

  @override
  State<MerchantRegisterScreen> createState() => _MerchantRegisterScreenState();
}

class _MerchantRegisterScreenState extends State<MerchantRegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _loading = false;
  String? _error;

  final SocialAuthService _socialAuthService = SocialAuthService();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    if (_loading) return;
    if (!_formKey.currentState!.validate()) return;
    if (_passwordCtrl.text != _confirmCtrl.text) {
      setState(() => _error = 'Passwords do not match');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final authStore = context.read<AuthStore>();
      await authStore.register(
        name: _nameCtrl.text.trim(),
        email: _emailCtrl.text.trim(),
        phone: _phoneCtrl.text.trim(),
        password: _passwordCtrl.text,
        baseUrl: apiBase,
        role: 'merchant',
      );

      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(
          context, '/onboarding/profile', (route) => false);
    } catch (err) {
      setState(() {
        _error = userMessage(err);
      });
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _handleSocialLogin(String provider) async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final providerLabel = provider[0].toUpperCase() + provider.substring(1);

    try {
      final socialAuth = await _socialAuthService.signIn(provider);
      if (socialAuth == null) {
        return;
      }

      final api = ApiClient(baseUrl: apiBase);
      final response = await api.post('/auth/social', {
        'provider': socialAuth.provider,
        'token': socialAuth.token,
        'role': 'merchant',
      });

      if (!mounted) return;

      if (response['status'] == 'phone_required' ||
          response['action'] == 'require_phone') {
        _showPhoneInputDialog(
          socialAuth.provider,
          socialAuth.token,
          socialAuth.email,
          socialAuth.name,
        );
        return;
      }

      final user = response['user'];
      final authToken = response['token'];
      if (authToken != null && user != null) {
        await context.read<AuthStore>().loginWithToken(authToken, user);
        if (mounted) {
          Navigator.pushNamedAndRemoveUntil(
              context, '/onboarding/profile', (route) => false);
        }
      }
    } catch (err, stack) {
      await FlutterLogger.logError(
        '$providerLabel login failed',
        details: {
          'provider': provider,
          'error': err.toString(),
        },
        stackTrace: stack,
      );
      if (mounted) {
        setState(() => _error = 'Social login failed: ${userFacingError(err)}');
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  void _showPhoneInputDialog(
      String provider, String token, String? email, String? name) {
    final phoneCtrl = TextEditingController();
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Phone Number Required'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (name != null || email != null) ...[
              Text(
                'Signing in as:',
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              ),
              Text(
                name ?? email ?? '',
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              if (name != null && email != null)
                Text(
                  email,
                  style: TextStyle(fontSize: 13, color: Colors.grey[600]),
                ),
              const Divider(height: 24),
            ],
            const Text(
                'Please provide your phone number to complete registration.'),
            const SizedBox(height: 16),
            TextField(
              controller: phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Phone Number',
                prefixIcon: Icon(Icons.phone),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              if (phoneCtrl.text.trim().isEmpty) return;
              final navigator = Navigator.of(context);
              Navigator.pop(dialogCtx);

              setState(() => _loading = true);
              try {
                final api = ApiClient(baseUrl: apiBase);
                final response = await api.post('/auth/social', {
                  'provider': provider,
                  'token': token,
                  'phone': phoneCtrl.text.trim(),
                  'email': email,
                  'name': name,
                  'role': 'merchant',
                });
                if (!mounted) return;
                final user = response['user'];
                final authToken = response['token'];
                if (authToken != null && user != null) {
                  await context
                      .read<AuthStore>()
                      .loginWithToken(authToken, user);
                }
                navigator.pushNamedAndRemoveUntil(
                    '/onboarding/profile', (route) => false);
              } catch (e) {
                if (mounted) setState(() => _error = userFacingError(e));
              } finally {
                if (mounted) setState(() => _loading = false);
              }
            },
            child: const Text('Complete'),
          ),
        ],
      ),
    );
  }

  Widget _buildSocialButton({
    required Widget icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        height: 56,
        decoration: BoxDecoration(
          border: Border.all(color: AppTheme.border),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            icon,
            const SizedBox(width: 12),
            Text(
              label,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 15,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: Column(
        children: [
          PremiumHeader(
            title: 'Create Account',
            subtitle: 'Join our merchant network today',
            onBack: Navigator.canPop(context) ? () => Navigator.maybePop(context) : null,
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 32, 24, 48),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                    SlideUpItem(
                      index: 0,
                      child: TextFormField(
                        controller: _nameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Full Name',
                          prefixIcon: Icon(Icons.person_outline_rounded),
                        ),
                        validator: (v) =>
                            (v == null || v.isEmpty) ? 'Required' : null,
                      ),
                    ),
                    const SizedBox(height: 20),
                    SlideUpItem(
                      index: 1,
                      child: TextFormField(
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Email Address',
                          prefixIcon: Icon(Icons.alternate_email_rounded),
                        ),
                        validator: (v) => (v == null || !v.contains('@'))
                            ? 'Invalid email'
                            : null,
                      ),
                    ),
                    const SizedBox(height: 20),
                    SlideUpItem(
                      index: 2,
                      child: TextFormField(
                        controller: _phoneCtrl,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'Phone Number',
                          prefixIcon: Icon(Icons.phone_iphone_rounded),
                        ),
                        validator: (v) =>
                            (v == null || v.isEmpty) ? 'Required' : null,
                      ),
                    ),
                    const SizedBox(height: 20),
                    SlideUpItem(
                      index: 3,
                      child: TextFormField(
                        controller: _passwordCtrl,
                        obscureText: _obscurePassword,
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.lock_outline_rounded),
                          suffixIcon: IconButton(
                            icon: Icon(_obscurePassword
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined),
                            onPressed: () => setState(
                                () => _obscurePassword = !_obscurePassword),
                          ),
                        ),
                        validator: (v) =>
                            (v != null && v.length < 6) ? 'Min 6 chars' : null,
                      ),
                    ),
                    const SizedBox(height: 20),
                    SlideUpItem(
                      index: 4,
                      child: TextFormField(
                        controller: _confirmCtrl,
                        obscureText: _obscureConfirmPassword,
                        decoration: InputDecoration(
                          labelText: 'Confirm Password',
                          prefixIcon: const Icon(Icons.lock_outline_rounded),
                          suffixIcon: IconButton(
                            icon: Icon(_obscureConfirmPassword
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined),
                            onPressed: () => setState(() =>
                                _obscureConfirmPassword =
                                    !_obscureConfirmPassword),
                          ),
                        ),
                        validator: (v) {
                          if (v == null || v.isEmpty) return 'Confirm your password';
                          if (v != _passwordCtrl.text) return 'Passwords do not match';
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(height: 24),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text(
                          'By creating an account, you agree to our ',
                          style: TextStyle(color: AppTheme.muted, fontSize: 12),
                        ),
                        GestureDetector(
                          onTap: () => Navigator.pushNamed(context, '/terms'),
                          child: const Text(
                            'Terms of Service',
                            style: TextStyle(
                              color: AppTheme.primary,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                        const Text(
                          ' and ',
                          style: TextStyle(color: AppTheme.muted, fontSize: 12),
                        ),
                        GestureDetector(
                          onTap: () => Navigator.pushNamed(context, '/terms'),
                          child: const Text(
                            'Privacy Policy',
                            style: TextStyle(
                              color: AppTheme.primary,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 48),
                    SlideUpItem(
                      index: 5,
                      child: ElevatedButton(
                        onPressed: _loading ? null : _handleSubmit,
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 18),
                        ),
                        child: _loading
                            ? const CircularProgressIndicator(
                                color: Colors.white, strokeWidth: 3)
                            : const Text('Register Business',
                                style: TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 16)),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 20),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                            color: AppTheme.error.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(12)),
                        child: Text(_error!,
                            style: const TextStyle(
                                color: AppTheme.error,
                                fontSize: 13,
                                fontWeight: FontWeight.w600),
                            textAlign: TextAlign.center),
                      ),
                    ],
                    const SizedBox(height: 32),
                    Row(
                      children: [
                        const Expanded(child: Divider()),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Text(
                            'OR',
                            style: TextStyle(
                              color: AppTheme.muted.withValues(alpha: 0.5),
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        const Expanded(child: Divider()),
                      ],
                    ),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        if (kIsWeb || Platform.isAndroid)
                          Expanded(
                            child: _buildSocialButton(
                              icon: Image.asset(
                                'assets/images/google_logo.png',
                                width: 24,
                                height: 24,
                                errorBuilder: (context, error, stackTrace) =>
                                    const Icon(Icons.g_mobiledata, size: 30),
                              ),
                              label: 'Google',
                              onTap: () => _handleSocialLogin('google'),
                            ),
                          ),
                        if (SocialAuthService
                            .isAppleAvailableOnCurrentPlatform) ...[
                          if (kIsWeb || Platform.isAndroid)
                            const SizedBox(width: 16),
                          Expanded(
                            child: _buildSocialButton(
                              icon: const Icon(Icons.apple,
                                  size: 28, color: Colors.black),
                              label: 'Apple',
                              onTap: () => _handleSocialLogin('apple'),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 32),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text("Already have an account?",
                            style: TextStyle(color: AppTheme.muted)),
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Sign In',
                              style: TextStyle(fontWeight: FontWeight.w900)),
                        ),
                      ],
                    ),
                      ],
                    ),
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
