import 'dart:async';
import 'package:core/api_client.dart';
import 'package:core/api_exception.dart';
import 'package:core/auth_store.dart';
import 'package:core/config.dart';
import 'package:core/logging/flutter_logger.dart';
import 'package:core/theme.dart';
import 'package:core/user_message.dart';
import 'package:core/utils/safe_map.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:provider/provider.dart';

import '../api_config.dart';
import 'package:core/ui_primitives.dart';

String? _firebaseVapidKey() {
  const fromDartDefine = String.fromEnvironment('FIREBASE_VAPID_KEY');
  if (fromDartDefine.isNotEmpty) return fromDartDefine;
  final fromDotenv = dotenv.env['FIREBASE_VAPID_KEY']?.trim();
  return fromDotenv == null || fromDotenv.isEmpty ? null : fromDotenv;
}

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
    _countdownTimer?.cancel();
    _animationController.dispose();
    _tokenRefreshSub?.cancel();
    _otpCtrl.dispose();
    super.dispose();
  }

  void _startCountdown() {
    if (mounted) {
      setState(() => _resendCountdown = 60);
    } else {
      _resendCountdown = 60;
    }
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
      if (res is! Map || res['token'] is! String || res['user'] is! Map) {
        throw ApiException('Invalid verification response from server');
      }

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
      if (!mounted) return;
      // Accounts created through the WhatsApp bot still have a placeholder email and a
      // password sent over chat: force them to secure it before reaching /home.
      if (res['needs_email_update'] == true) {
        Navigator.pushNamedAndRemoveUntil(
            context, '/edit-profile', (route) => false);
      } else {
        Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
      }
    } catch (e, stack) {
      if (!mounted) return;
      final errorMessage = userMessage(e);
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
    if (_resending || _resendCountdown > 0 || _phone.isEmpty) return;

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
      final vapidKey = _firebaseVapidKey();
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

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      fullBleed: true,
      body: AuthHeroScaffold(
        fadeAnimation: _fadeAnimation,
        slideAnimation: _slideAnimation,
        onBack: Navigator.canPop(context) ? () => Navigator.maybePop(context) : null,
        heroTitle: 'Verify your\nnumber',
        heroSubtitle: _phone.isEmpty
            ? "We sent a 6-digit code via ${_channel == 'whatsapp' ? 'WhatsApp' : 'SMS'}."
            : "We sent a 6-digit code to $_phone via ${_channel == 'whatsapp' ? 'WhatsApp' : 'SMS'}.",
        formCard: Form(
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
                                prefixIcon:
                                    const Icon(Icons.verified_user_outlined),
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
                                if (value.trim().length != 6) {
                                  return 'Enter the complete 6-digit code';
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
                            // Resend Buttons
                            Center(
                              child: _resending
                                  ? const Padding(
                                      padding: EdgeInsets.symmetric(vertical: 8),
                                      child: SizedBox(
                                        height: 20,
                                        width: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: AppTheme.primary,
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
    );
  }
}
