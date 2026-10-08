import 'dart:async';
import 'package:core/api_client.dart';
import 'package:core/api_exception.dart';
import 'package:core/auth_store.dart';
import 'package:core/user_message.dart';
import 'package:core/config.dart';
import 'package:core/logging/flutter_logger.dart';
import 'package:core/theme.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:provider/provider.dart';

import '../api_config.dart';
import 'package:core/ui_primitives.dart';

class RiderOtpVerificationScreen extends StatefulWidget {
  const RiderOtpVerificationScreen({super.key});

  @override
  State<RiderOtpVerificationScreen> createState() =>
      _RiderOtpVerificationScreenState();
}

class _RiderOtpVerificationScreenState
    extends State<RiderOtpVerificationScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _otpCtrl = TextEditingController();
  bool _verifying = false;
  bool _resending = false;
  int _resendCountdown = 0;
  Timer? _countdownTimer;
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
    _startCountdown();
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );

    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeIn),
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.1),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeOut),
    );

    _animationController.forward();
  }

  void _startCountdown() {
    setState(() => _resendCountdown = 60);
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        if (_resendCountdown > 0) {
          _resendCountdown--;
        } else {
          timer.cancel();
        }
      });
    });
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
    _countdownTimer?.cancel();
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
      final res = await api.post('/driver/otp/verify', payload);

      if (!mounted) return;
      if (res is! Map || res['token'] is! String || res['user'] is! Map) {
        throw ApiException('Invalid verification response from server');
      }

      final userPayload = _normalizeMap(res['user']);
      if (userPayload == null) {
        throw ApiException('Unable to parse user payload');
      }
      await auth.loginWithToken(
        res['token'] as String,
        userPayload,
      );
      if (await _messagingSupported()) {
        try {
          await _registerFcmToken(auth);
          _tokenRefreshSub ??= FirebaseMessaging.instance.onTokenRefresh.listen(
            (token) => _registerFcmToken(auth, overrideToken: token),
          );
        } catch (e) {
          debugPrint('FCM token registration failed (non-fatal): $e');
        }
      }

      if (!mounted) return;
      final nextRoute = _determineNextRoute(auth);
      Navigator.pushNamedAndRemoveUntil(context, nextRoute, (route) => false);
    } catch (e, stack) {
      if (!mounted) return;
      final errorMessage = userMessage(e);
      await FlutterLogger.logError(
        'Rider OTP verification failed',
        details: {
          'phone': _phone,
          'code': _otpCtrl.text.trim(),
          'channel': _channel,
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
          _verifying = false;
        });
      }
    }
  }

  Future<void> _resend(String channel) async {
    if (_resending || _resendCountdown > 0 || _phone.isEmpty) return;

    setState(() {
      _resending = true;
      _error = null;
    });

    try {
      final api = ApiClient(baseUrl: apiBase);
      await api.post('/driver/otp/resend', {
        'phone': _phone,
        'channel': channel,
      });
      if (!mounted) return;
      _startCountdown();
      setState(() {
        _channel = channel;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Verification code sent via ${channel == 'whatsapp' ? 'WhatsApp' : 'SMS'}!',
          ),
          backgroundColor: channel == 'whatsapp'
              ? const Color(0xFF075E54)
              : AppTheme.primary,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e, stack) {
      if (!mounted) return;
      final errorMessage = userMessage(e);
      await FlutterLogger.logError(
        'Rider OTP resend failed',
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

  Future<void> _registerFcmToken(AuthStore auth,
      {String? overrideToken}) async {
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
    };
  }

  Map<String, dynamic>? _normalizeArgs(Object? raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) {
      return raw.map((key, value) => MapEntry(key.toString(), value));
    }
    return null;
  }

  // Compatibility helper: normalize arbitrary map-like objects to Map<String, dynamic>
  Map<String, dynamic>? _normalizeMap(Object? raw) => _normalizeArgs(raw);

  String _determineNextRoute(AuthStore auth) {
    final user = auth.user;
    final rider = _normalizeMap(user?['driver']) ?? {};
    final status = (rider['onboarding_status'] ?? 'pending_profile') as String;

    // Direct to dashboard if documents submitted OR approved
    final onboardedStatuses = [
      'pending_payout',
      'pending_safety',
      'pending_review',
      'approved',
      'completed'
    ];

    if (onboardedStatuses.contains(status)) {
      return '/dashboard';
    }

    switch (status) {
      case 'pending_profile':
        return '/onboarding/profile';
      case 'pending_vehicle':
        return '/onboarding/motorcycle';
      case 'pending_documents':
        return '/onboarding/documents';
      default:
        return '/dashboard';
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
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.05),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: IconButton(
                          icon: const Icon(Icons.arrow_back, size: 20),
                          padding: EdgeInsets.zero,
                          onPressed: () => Navigator.pop(context),
                        ),
                      ),
                    ),
                    const SizedBox(height: 32),
                    Center(
                      child: Image.asset(
                        'assets/images/delivery_truck.png',
                        width: 180,
                        height: 180,
                        errorBuilder: (context, error, stackTrace) {
                          return Container(
                            width: 180,
                            height: 180,
                            decoration: BoxDecoration(
                              color: AppTheme.primary.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(90),
                            ),
                            child: Icon(
                              Icons.delivery_dining,
                              size: 90,
                              color: AppTheme.primary,
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 32),
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.05),
                            blurRadius: 20,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Verify your number',
                              style: Theme.of(context)
                                  .textTheme
                                  .headlineSmall
                                  ?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    color: Colors.black87,
                                  ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _phone.isEmpty
                                  ? "We sent a 6-digit code via ${_channel == 'whatsapp' ? 'WhatsApp' : 'SMS'}."
                                  : "We sent a 6-digit code to $_phone via ${_channel == 'whatsapp' ? 'WhatsApp' : 'SMS'}.",
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(
                                    color: Colors.grey[600],
                                  ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 32),
                            TextFormField(
                              controller: _otpCtrl,
                              keyboardType: TextInputType.number,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 8,
                              ),
                              decoration: InputDecoration(
                                labelText: 'Verification code',
                                hintText: '123456',
                                prefixIcon: const Icon(
                                  Icons.verified_user_outlined,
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
                                  borderSide: BorderSide(
                                    color: AppTheme.primary,
                                    width: 2,
                                  ),
                                ),
                                errorBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: const BorderSide(
                                    color: Colors.red,
                                    width: 1,
                                  ),
                                ),
                                focusedErrorBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: const BorderSide(
                                    color: Colors.red,
                                    width: 2,
                                  ),
                                ),
                                counterText: '',
                              ),
                              maxLength: 6,
                              validator: (value) {
                                if (value == null || value.trim().isEmpty) {
                                  return 'Enter the code you received';
                                }
                                if (value.trim().length != 6) {
                                  return 'Enter the complete 6-digit code';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 24),
                            if (_error != null) ...[
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.red.shade50,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: Colors.red.shade200,
                                    width: 1,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.error_outline,
                                      color: Colors.red.shade700,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        _error!,
                                        style: TextStyle(
                                          color: Colors.red.shade700,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],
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
                                  disabledBackgroundColor:
                                      AppTheme.primary.withValues(alpha: 0.6),
                                ),
                                child: _verifying
                                    ? const SizedBox(
                                        height: 24,
                                        width: 24,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          valueColor:
                                              AlwaysStoppedAnimation<Color>(
                                            Colors.white,
                                          ),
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
                            Center(
                              child: _resending
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        valueColor: AlwaysStoppedAnimation<Color>(
                                          AppTheme.primary,
                                        ),
                                      ),
                                    )
                                  : _resendCountdown > 0
                                      ? Text(
                                          'Resend code in $_resendCountdown seconds',
                                          style: const TextStyle(
                                            color: AppTheme.muted,
                                            fontWeight: FontWeight.w500,
                                          ),
                                          textAlign: TextAlign.center,
                                        )
                                      : Wrap(
                                          alignment: WrapAlignment.center,
                                          spacing: 12,
                                          runSpacing: 6,
                                          children: [
                                            TextButton.icon(
                                              onPressed: () => _resend('whatsapp'),
                                              icon: const Icon(
                                                Icons.chat_bubble_outline,
                                                size: 16,
                                                color: Color(0xFF25D366),
                                              ),
                                              label: Text(
                                                _channel == 'whatsapp'
                                                    ? 'Resend via WhatsApp'
                                                    : 'Send via WhatsApp',
                                                style: const TextStyle(
                                                  color: Color(0xFF075E54),
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                            TextButton.icon(
                                              onPressed: () => _resend('sms'),
                                              icon: const Icon(
                                                Icons.sms_outlined,
                                                size: 16,
                                                color: AppTheme.primary,
                                              ),
                                              label: Text(
                                                _channel == 'sms'
                                                    ? 'Resend via SMS'
                                                    : 'Send via SMS',
                                                style: const TextStyle(
                                                  color: AppTheme.primary,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                            ),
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
