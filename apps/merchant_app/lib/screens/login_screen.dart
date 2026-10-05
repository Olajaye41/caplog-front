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
import 'package:google_fonts/google_fonts.dart';
import '../api_config.dart';

class MerchantLoginScreen extends StatefulWidget {
  const MerchantLoginScreen({super.key});

  @override
  State<MerchantLoginScreen> createState() => _MerchantLoginScreenState();
}

class _MerchantLoginScreenState extends State<MerchantLoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _phoneCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _loading = false;
  String? _error;
  bool _obscurePassword = true;

  final SocialAuthService _socialAuthService = SocialAuthService();

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    if (_loading) return;
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final authStore = context.read<AuthStore>();
      final response = await authStore.login(
        identifier: _phoneCtrl.text.trim(),
        password: _passwordCtrl.text,
        baseUrl: apiBase,
        usePhone: true,
        role: 'merchant',
      );

      final user = response['user'];
      final profile = user['profile'];

      if (profile == null || profile['role'] != 'merchant') {
        await authStore.logout();
        throw Exception('This account is not a merchant account.');
      }

      if (!mounted) return;
      _routeAfterLogin(user);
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

  void _routeAfterLogin(Map<String, dynamic> user) {
    final merchant = user['merchant'];
    if (merchant == null) {
      Navigator.pushNamedAndRemoveUntil(
          context, '/onboarding/profile', (route) => false);
    } else if (merchant['approval_status'] == 'approved') {
      Navigator.pushNamedAndRemoveUntil(
          context, '/dashboard', (route) => false);
    } else if (merchant['approval_status'] == 'pending') {
      Navigator.pushNamedAndRemoveUntil(
          context, '/onboarding/review', (route) => false);
    } else {
      // Fallback for rejected or other statuses
      Navigator.pushNamedAndRemoveUntil(
          context, '/onboarding/profile', (route) => false);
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
          _routeAfterLogin(user);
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
                  if (mounted) _routeAfterLogin(user);
                  return;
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
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          // Background Gradient Element
          Positioned(
            top: -100,
            right: -100,
            child: Container(
              width: 300,
              height: 300,
              decoration: BoxDecoration(
                color: AppTheme.primary.withValues(alpha: 0.05),
                shape: BoxShape.circle,
              ),
            ),
          ),
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 48),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                  const SizedBox(height: 36),
                  BounceIn(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: AppTheme.primarySoft,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: const Icon(Icons.storefront_rounded,
                            size: 56, color: AppTheme.primary),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Welcome Back',
                    style: GoogleFonts.inter(
                      fontSize: 32,
                      fontWeight: FontWeight.w900,
                      color: AppTheme.text,
                      letterSpacing: -1,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Access your merchant dashboard and manage your orders in real time.',
                    style: GoogleFonts.inter(
                      fontSize: 14.5,
                      color: AppTheme.muted,
                      height: 1.45,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 28),
                  Form(
                    key: _formKey,
                    child: Column(
                      children: [
                        SlideUpItem(
                          index: 0,
                          child: TextFormField(
                            controller: _phoneCtrl,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                              labelText: 'Phone Number',
                              prefixIcon: Icon(Icons.phone_iphone_rounded),
                              hintText: 'Enter your registered phone',
                            ),
                            validator: (v) =>
                                (v == null || v.isEmpty) ? 'Required' : null,
                          ),
                        ),
                        const SizedBox(height: 20),
                        SlideUpItem(
                          index: 1,
                          child: TextFormField(
                            controller: _passwordCtrl,
                            obscureText: _obscurePassword,
                            decoration: InputDecoration(
                              labelText: 'Password',
                              prefixIcon:
                                  const Icon(Icons.lock_outline_rounded),
                              suffixIcon: IconButton(
                                icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_rounded
                                        : Icons.visibility_off_rounded,
                                    size: 20),
                                onPressed: () => setState(
                                    () => _obscurePassword = !_obscurePassword),
                              ),
                            ),
                            validator: (v) =>
                                (v == null || v.isEmpty) ? 'Required' : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () =>
                          Navigator.pushNamed(context, '/forgot-password'),
                      child: const Text('Forgot Password?',
                          style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                  const SizedBox(height: 32),
                  SlideUpItem(
                    index: 2,
                    child: ElevatedButton(
                      onPressed: _loading ? null : _handleSubmit,
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        elevation: 4,
                        shadowColor: AppTheme.primary.withValues(alpha: 0.3),
                      ),
                      child: _loading
                          ? const CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 3)
                          : const Text('Sign In to Account',
                              style: TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w800)),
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
                      if (SocialAuthService.isAppleAvailableOnCurrentPlatform) ...[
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
                      const Text("Don't have an account?",
                          style: TextStyle(color: AppTheme.muted)),
                      TextButton(
                        onPressed: () =>
                            Navigator.pushNamed(context, '/register'),
                        child: const Text('Create One',
                            style: TextStyle(fontWeight: FontWeight.w900)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: () => Navigator.pushNamed(context, '/terms'),
                    child: Text(
                      'Terms & Privacy Policy',
                      style: TextStyle(
                        color: AppTheme.muted.withValues(alpha: 0.7),
                        fontSize: 13,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pushNamed(context, '/help'),
                    child: Text(
                      'Help & Support',
                      style: TextStyle(
                        color: AppTheme.muted.withValues(alpha: 0.7),
                        fontSize: 13,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                    const SizedBox(height: 24),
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
