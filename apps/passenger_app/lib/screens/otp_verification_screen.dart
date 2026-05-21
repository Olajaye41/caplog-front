import 'dart:async';
import 'package:core/api_client.dart';
import 'package:core/api_exception.dart';
import 'package:core/auth_store.dart';
import 'package:core/config.dart';
import 'package:core/logging/flutter_logger.dart';
import 'package:core/theme.dart';
import 'package:core/utils/safe_map.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:provider/provider.dart';

import '../api_config.dart';
import 'package:core/ui_primitives.dart';

class PassengerOtpVerificationScreen extends StatefulWidget {
  const PassengerOtpVerificationScreen({super.key});

  @override
  State<PassengerOtpVerificationScreen> createState() =>
      _PassengerOtpVerificationScreenState();
}

class _PassengerOtpVerificationScreenState
    extends State<PassengerOtpVerificationScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _otpCtrl = TextEditingController();
  bool _verifying = false;
  bool _resending = false;
  String? _error;
  String _phone = '';
  String? _name;
  String? _email;
  String? _password;
  String _channel = 'sms';
  StreamSubscription<String>? _tokenRefreshSub;
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _slideAnimation;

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
  void didChangeDependencies() {
    super.didChangeDependencies();
    final args = _normalizeArgs(
      ModalRoute.of(context)?.settings.arguments,
    );
    _phone = (args?['phone'] ?? '') as String;
    _channel = (args?['channel'] as String?) ?? 'sms';
    _name = args?['name'] as String?;
    _email = args?['email'] as String?;
    _password = args?['password'] as String?;
  }

  @override
  void dispose() {
    _animationController.dispose();
    _tokenRefreshSub?.cancel();
    _otpCtrl.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (!_formKey.currentState!.validate() || _verifying) return;
    final auth = context.read<AuthStore>();

    setState(() {
      _verifying = true;
      _error = null;
    });

    try {
      final api = ApiClient(baseUrl: apiBase);
      final payload = <String, dynamic>{
        'phone': _phone,
        'code': _otpCtrl.text.trim(),
        'channel': _channel,
        if (_name != null && _name!.isNotEmpty) 'name': _name,
        if (_email != null && _email!.isNotEmpty) 'email': _email,
        if (_password != null && _password!.isNotEmpty) 'password': _password,
      };
      final res = await api.post('/passenger/otp/verify', payload);

      if (!mounted) return;
      if (res is Map && res['token'] is String && res['user'] is Map) {
        final userPayload = safeMap(res['user']);
        await auth.loginWithToken(
          res['token'] as String,
          userPayload,
        );
        if (await _messagingSupported()) {
          try {
            await _registerFcmToken(auth);
            _tokenRefreshSub ??=
                FirebaseMessaging.instance.onTokenRefresh.listen(
              (token) => _registerFcmToken(auth, overrideToken: token),
            );
          } catch (e) {
            debugPrint('FCM token registration failed (non-fatal): $e');
          }
        }
      }
      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
    } catch (e, stack) {
      if (!mounted) return;
      final errorMessage = e is ApiException ? e.message : e.toString();
      await FlutterLogger.logError(
        'Passenger OTP verification failed',
        details: {
          'phone': _phone,
          'code': _otpCtrl.text.trim(),
          'channel': _channel,
          'error': errorMessage,
        },
        stackTrace: stack,
      );
      if (!mounted) return;
      setState(() {
        _error = errorMessage;
      });
    } finally {
      if (mounted) {
        setState(() {
          _verifying = false;
        });
      }
    }
  }

  Future<void> _resend(String channel) async {
    if (_resending || _phone.isEmpty) return;

    setState(() {
      _resending = true;
      _error = null;
    });

    try {
      final api = ApiClient(baseUrl: apiBase);
      await api.post('/passenger/otp/resend', {
        'phone': _phone,
        'channel': channel,
      });
      if (!mounted) return;
      setState(() {
        _channel = channel;
      });
    } catch (e, stack) {
      if (!mounted) return;
      final errorMessage = e is ApiException ? e.message : e.toString();
      await FlutterLogger.logError(
        'Passenger OTP resend failed',
        details: {
          'phone': _phone,
          'channel': channel,
          'error': errorMessage,
        },
        stackTrace: stack,
      );
      setState(() {
        _error = errorMessage;
      });
    } finally {
      if (mounted) {
        setState(() {
          _resending = false;
        });
      }
    }
  }


  Future<void> _registerFcmToken(AuthStore auth, {String? overrideToken}) async {
    final token = auth.token;
    final fcmToken = overrideToken ?? await _getFcmToken();
    if (token == null || fcmToken == null) return;
    final api = ApiClient(baseUrl: CoreConfig.apiBase, authToken: token);
    try {
      await api.post('/notifications/token', {
        'token': fcmToken,
        'platform': _platformLabel(),
      });
    } catch (_) {
      // best effort only
    }
  }

  Future<bool> _messagingSupported() async {
    if (Firebase.apps.isEmpty) return false;
    if (kIsWeb) {
      return FirebaseMessaging.instance.isSupported();
    }
    return true;
  }

  Future<String?> _getFcmToken() async {
    if (!await _messagingSupported()) return null;
    if (kIsWeb) {
      final vapidKey = dotenv.env['FIREBASE_VAPID_KEY'];
      debugPrint('DEBUG FCM WEB: vapidKey = $vapidKey');
      return FirebaseMessaging.instance.getToken(vapidKey: vapidKey);
    }
    return FirebaseMessaging.instance.getToken();
  }

  String _platformLabel() {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      TargetPlatform.macOS => 'macos',
      TargetPlatform.windows => 'windows',
      TargetPlatform.linux => 'linux',
      TargetPlatform.fuchsia => 'fuchsia',
      _ => 'unknown',
    };
  }

  Map<String, dynamic>? _normalizeArgs(Object? raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return raw.map((key, value) => MapEntry(key.toString(), value));
    }
    return null;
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
                    // Back Button
                    Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.arrow_back),
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.white,
                          padding: const EdgeInsets.all(12),
                        ),
                      ),
                    ),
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
                      'Enter verification code',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: AppTheme.text,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      "We sent a 6-digit code to $_phone via SMS",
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
                            // OTP Input
                            TextFormField(
                              controller: _otpCtrl,
                              keyboardType: TextInputType.number,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 8,
                              ),
                              maxLength: 6,
                              decoration: InputDecoration(
                                labelText: 'Verification code',
                                hintText: '000000',
                                prefixIcon: const Icon(Icons.verified_user_outlined),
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
                                counterText: '',
                              ),
                              validator: (value) {
                                if (value == null || value.trim().isEmpty) {
                                  return 'Enter the code you received';
                                }
                                if (value.trim().length < 4) {
                                  return 'Code looks too short';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 24),
                            // Verify Button
                            SizedBox(
                              height: 56,
                              child: ElevatedButton(
                                onPressed: _verifying ? null : _verify,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.primary,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  elevation: 0,
                                ),
                                child: _verifying
                                    ? const SizedBox(
                                        height: 24,
                                        width: 24,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.5,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Text(
                                        'Verify & continue',
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            // Resend Button
                            Center(
                              child: TextButton(
                                onPressed: _resending
                                    ? null
                                    : () => _resend('sms'),
                                child: _resending
                                    ? const SizedBox(
                                        height: 16,
                                        width: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: AppTheme.primary,
                                        ),
                                      )
                                    : const Text(
                                        'Resend code',
                                        style: TextStyle(
                                          color: AppTheme.primary,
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
                          ],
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
}
