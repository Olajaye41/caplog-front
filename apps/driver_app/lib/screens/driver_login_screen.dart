import 'package:core/api_client.dart';
import 'package:core/api_exception.dart';
import 'package:core/logging/flutter_logger.dart';
import 'package:core/theme.dart';
import 'package:flutter/material.dart';

import '../api_config.dart';
import 'package:core/ui_primitives.dart';

import 'package:google_sign_in/google_sign_in.dart';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:provider/provider.dart';
import 'package:core/auth_store.dart';

class DriverLoginScreen extends StatefulWidget {
  const DriverLoginScreen({super.key});

  @override
  State<DriverLoginScreen> createState() => _DriverLoginScreenState();
}

class _DriverLoginScreenState extends State<DriverLoginScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _phoneCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _loading = false;
  String? _error;
  bool _obscurePassword = true;
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

  final GoogleSignIn _googleSignIn = GoogleSignIn(
    clientId: kIsWeb || Platform.isAndroid
        ? '654935455660-uie9jjt5j5bh43sikue0ajlepbf0s8l8.apps.googleusercontent.com'
        : null,
  );

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeOut),
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.3),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeOut),
    );
    _animationController.forward();
  }

  @override
  void dispose() {
    _animationController.dispose();
    _phoneCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendOtp(String channel) async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final phone = _phoneCtrl.text.trim();
    try {
      final api = ApiClient(baseUrl: apiBase);
      await api.post('/driver/otp/request', {
        'phone': phone,
        'channel': channel,
      });
      if (!mounted) return;
      Navigator.pushNamed(
        context,
        '/otp',
        arguments: {
          'phone': phone,
          'channel': channel,
          'password': _passwordCtrl.text,
        },
      );
    } catch (err, stack) {
      await FlutterLogger.logError(
        'Driver login OTP request failed',
        details: {
          'phone': phone,
          'channel': channel,
          'error': err.toString(),
        },
        stackTrace: stack,
      );
      if (!mounted) return;
      final errorMessage = err is ApiException ? err.message : err.toString();
      setState(() {
        _error = errorMessage;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(errorMessage),
          backgroundColor: AppTheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _handleSubmit() async {
    if (_loading) return;
    if (!_formKey.currentState!.validate()) return;
    final isValid = await _checkCredentials();
    if (!isValid) return;
    await _sendOtp('sms');
  }

  Future<bool> _checkCredentials() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final phone = _phoneCtrl.text.trim();
    final password = _passwordCtrl.text;
    try {
      final api = ApiClient(baseUrl: apiBase);
      await api.post('/auth/login/check', {
        'phone': phone,
        'password': password,
      });
      return true;
    } catch (err, stack) {
      await FlutterLogger.logError(
        'Driver login credential check failed',
        details: {
          'phone': phone,
          'error': err.toString(),
        },
        stackTrace: stack,
      );
      final errorMessage = err is ApiException ? err.message : err.toString();
      setState(() {
        _error = errorMessage;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(errorMessage),
          backgroundColor: AppTheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return false;
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFFE8F6EC),
              Colors.white,
              Color(0xFFF3FBDD),
            ],
          ),
        ),
        child: SafeArea(
          child: FadeTransition(
            opacity: _fadeAnimation,
            child: SlideTransition(
              position: _slideAnimation,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 20),
                    // 3D Delivery Image
                    Center(
                      child: Image.network(
                        'https://cdn3d.iconscout.com/3d/premium/thumb/delivery-bike-3d-icon-download-in-png-blend-fbx-gltf-file-formats--scooter-fast-shipping-logistics-pack-transportation-icons-7235504.png',
                        width: 180,
                        height: 180,
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stackTrace) {
                          // Fallback to icon if image fails to load
                          return Container(
                            width: 120,
                            height: 120,
                            decoration: BoxDecoration(
                              color: AppTheme.primary.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Icon(
                              Icons.delivery_dining,
                              size: 60,
                              color: AppTheme.primary,
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Welcome, rider!',
                      style:
                          Theme.of(context).textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: AppTheme.text,
                              ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Sign in to start accepting deliveries',
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                            color: AppTheme.muted,
                          ),
                    ),
                    const SizedBox(height: 48),
                    // Form Card
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.05),
                            blurRadius: 20,
                            offset: const Offset(0, 10),
                          ),
                        ],
                      ),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Phone Input
                            TextFormField(
                              controller: _phoneCtrl,
                              keyboardType: TextInputType.phone,
                              textInputAction: TextInputAction.next,
                              style: const TextStyle(fontSize: 16),
                              decoration: InputDecoration(
                                labelText: 'Phone number',
                                hintText: '0801 234 5678',
                                prefixIcon: const Icon(Icons.phone_outlined),
                                filled: true,
                                fillColor: AppTheme.bg,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: BorderSide.none,
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: BorderSide.none,
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: const BorderSide(
                                    color: AppTheme.primary,
                                    width: 2,
                                  ),
                                ),
                                errorBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: const BorderSide(
                                    color: AppTheme.error,
                                    width: 1,
                                  ),
                                ),
                              ),
                              validator: (value) {
                                if (value == null || value.trim().isEmpty) {
                                  return 'Enter your phone number';
                                }
                                if (value.trim().length < 7) {
                                  return 'Phone number looks too short';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),
                            // Password Input
                            TextFormField(
                              controller: _passwordCtrl,
                              obscureText: _obscurePassword,
                              textInputAction: TextInputAction.done,
                              onFieldSubmitted: (_) => _handleSubmit(),
                              style: const TextStyle(fontSize: 16),
                              decoration: InputDecoration(
                                labelText: 'Password',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      _obscurePassword = !_obscurePassword;
                                    });
                                  },
                                ),
                                filled: true,
                                fillColor: AppTheme.bg,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: BorderSide.none,
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: BorderSide.none,
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: const BorderSide(
                                    color: AppTheme.primary,
                                    width: 2,
                                  ),
                                ),
                                errorBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: const BorderSide(
                                    color: AppTheme.error,
                                    width: 1,
                                  ),
                                ),
                              ),
                              validator: (value) {
                                if (value == null || value.isEmpty) {
                                  return 'Enter your password';
                                }
                                if (value.length < 4) {
                                  return 'Password must be at least 4 characters';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 12),
                            // Forgot Password
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: () {
                                  Navigator.pushNamed(
                                      context, '/driver-forgot-password');
                                },
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                ),
                                child: const Text(
                                  'Forgot password?',
                                  style: TextStyle(
                                    color: AppTheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 24),
                            // Sign In Button
                            SizedBox(
                              height: 56,
                              child: ElevatedButton(
                                onPressed: _loading ? null : _handleSubmit,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.primary,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  elevation: 0,
                                ),
                                child: _loading
                                    ? const SizedBox(
                                        height: 24,
                                        width: 24,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Text(
                                        'Sign in',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                              ),
                            ),
                            if (_error != null) ...[
                              const SizedBox(height: 16),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: AppTheme.errorLight,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.error_outline,
                                      color: AppTheme.error,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        _error!,
                                        style: const TextStyle(
                                          color: AppTheme.error,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 24),
                            // Divider
                            Row(
                              children: [
                                const Expanded(child: Divider()),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16),
                                  child: Text(
                                    'OR',
                                    style: TextStyle(
                                      color: AppTheme.muted.withOpacity(0.5),
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                const Expanded(child: Divider()),
                              ],
                            ),
                            const SizedBox(height: 24),
                            // Social Buttons
                            Row(
                              children: [
                                if (kIsWeb || Platform.isAndroid)
                                  Expanded(
                                    child: _buildSocialButton(
                                      icon: Image.network(
                                        'https://cdn1.iconfinder.com/data/icons/google-s-logo/150/Google_Icons-09-512.png',
                                        width: 24,
                                        height: 24,
                                        errorBuilder:
                                            (context, error, stackTrace) =>
                                                const Icon(Icons.g_mobiledata,
                                                    size: 30),
                                      ),
                                      label: 'Google',
                                      onTap: () => _handleSocialLogin('google'),
                                    ),
                                  ),
                                if (kIsWeb || Platform.isIOS) ...[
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
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 32),
                    // Sign Up Link
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text(
                          'New driver? ',
                          style: TextStyle(color: AppTheme.muted),
                        ),
                        TextButton(
                          onPressed: _loading
                              ? null
                              : () => Navigator.pushReplacementNamed(
                                    context,
                                    '/register',
                                  ),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                          ),
                          child: const Text(
                            'Create an account',
                            style: TextStyle(
                              color: AppTheme.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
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
                  ],
                ),
              ),
            ),
          ),
        ),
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

  Future<void> _handleSocialLogin(String provider) async {
    if (provider != 'google') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$provider login is temporarily disabled.'),
          backgroundColor: AppTheme.primary,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _loading = true);
    try {
      // Force account selection by signing out first
      await _googleSignIn.signOut();

      final GoogleSignInAccount? googleUser = await _googleSignIn.signIn();
      if (googleUser == null) {
        setState(() => _loading = false);
        return;
      }

      final GoogleSignInAuthentication googleAuth =
          await googleUser.authentication;
      final String? idToken = googleAuth.idToken;

      if (idToken == null) {
        throw Exception('Failed to get ID token from Google');
      }

      final api = ApiClient(baseUrl: apiBase);
      final response = await api.post('/auth/social', {
        'provider': 'google',
        'token': idToken,
        'role': 'driver',
      });

      if (!mounted) return;

      if (response['status'] == 'phone_required' ||
          response['action'] == 'require_phone') {
        _showPhoneInputDialog(
          'google',
          idToken,
          googleUser.email,
          googleUser.displayName,
        );
        return;
      }

      final user = response['user'];
      final authToken = response['token'];
      if (authToken != null && user != null) {
        await context.read<AuthStore>().loginWithToken(authToken, user);

        if (mounted) {
          final driver = user['driver'];
          if (driver != null) {
            final status =
                driver['onboarding_status']?.toString() ?? 'pending_profile';
            final onboardedStatuses = [
              'pending_payout',
              'pending_safety',
              'pending_review',
              'approved',
              'completed'
            ];

            if (onboardedStatuses.contains(status)) {
              Navigator.pushNamedAndRemoveUntil(
                  context, '/dashboard', (route) => false);
            } else {
              String nextRoute = '/onboarding/profile';
              if (status == 'pending_vehicle')
                nextRoute = '/onboarding/motorcycle';
              if (status == 'pending_documents')
                nextRoute = '/onboarding/documents';
              Navigator.pushNamedAndRemoveUntil(
                  context, nextRoute, (route) => false);
            }
          } else {
            Navigator.pushNamedAndRemoveUntil(
                context, '/dashboard', (route) => false);
          }
        }
      }
    } catch (err, stack) {
      await FlutterLogger.logError(
        'Google login failed',
        details: {'error': err.toString()},
        stackTrace: stack,
      );
      if (mounted) {
        setState(() => _error = 'Social login failed: ${err.toString()}');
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
                  email!,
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
                  'role': 'driver',
                });
                if (!mounted) return;
                final user = response['user'];
                final authToken = response['token'];
                if (authToken != null && user != null) {
                  await context
                      .read<AuthStore>()
                      .loginWithToken(authToken, user);
                }

                if (user != null && user['driver'] != null) {
                  final driver = user['driver'];
                  final status = driver['onboarding_status']?.toString() ??
                      'pending_profile';
                  final onboardedStatuses = [
                    'pending_payout',
                    'pending_safety',
                    'pending_review',
                    'approved',
                    'completed'
                  ];

                  if (onboardedStatuses.contains(status)) {
                    navigator.pushNamedAndRemoveUntil(
                        '/dashboard', (route) => false);
                  } else {
                    String nextRoute = '/onboarding/profile';
                    if (status == 'pending_vehicle')
                      nextRoute = '/onboarding/motorcycle';
                    if (status == 'pending_documents')
                      nextRoute = '/onboarding/documents';
                    navigator.pushNamedAndRemoveUntil(
                        nextRoute, (route) => false);
                  }
                  return;
                }
                navigator.pushNamedAndRemoveUntil(
                    '/dashboard', (route) => false);
              } catch (e) {
                if (mounted) setState(() => _error = e.toString());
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
}
