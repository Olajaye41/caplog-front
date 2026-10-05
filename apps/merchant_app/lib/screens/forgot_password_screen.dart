import 'dart:async';

import 'package:core/api_client.dart';
import 'package:core/user_message.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../api_config.dart';

class MerchantForgotPasswordScreen extends StatefulWidget {
  const MerchantForgotPasswordScreen({super.key});

  @override
  State<MerchantForgotPasswordScreen> createState() =>
      _MerchantForgotPasswordScreenState();
}

class _MerchantForgotPasswordScreenState
    extends State<MerchantForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _phoneCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();

  bool _loading = false;
  bool _codeSent = false;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  String _channel = 'whatsapp';
  int _resendCountdown = 0;
  String? _error;
  String? _success;
  Timer? _countdownTimer;

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _phoneCtrl.dispose();
    _codeCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    super.dispose();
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

  Future<void> _requestOtp({bool isResend = false, String? channel}) async {
    if (_loading) return;
    if (!isResend && !_formKey.currentState!.validate()) return;

    setState(() {
      _loading = true;
      _error = null;
      _success = null;
    });

    final targetChannel = channel ?? _channel;
    try {
      final api = ApiClient(baseUrl: apiBase);
      await api.post('/auth/forgot-password/request', {
        'phone': _phoneCtrl.text.trim(),
        'channel': targetChannel,
        'role': 'merchant',
      });

      if (!mounted) return;
      setState(() {
        _channel = targetChannel;
        _codeSent = true;
        _success = 'Reset code sent successfully via ${targetChannel == 'whatsapp' ? 'WhatsApp' : 'SMS'}.';
      });
      _startCountdown();
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = userMessage(err);
      });
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _resetPassword() async {
    if (_loading) return;
    if (!_formKey.currentState!.validate()) return;

    if (_passwordCtrl.text != _confirmPasswordCtrl.text) {
      setState(() => _error = 'Passwords do not match');
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _success = null;
    });

    try {
      final api = ApiClient(baseUrl: apiBase);
      await api.post('/auth/forgot-password/reset', {
        'phone': _phoneCtrl.text.trim(),
        'code': _codeCtrl.text.trim(),
        'password': _passwordCtrl.text,
        'role': 'merchant',
      });

      if (!mounted) return;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  color: AppTheme.successLight,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check_circle_outline,
                  size: 56,
                  color: AppTheme.success,
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'Password Reset',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              const Text(
                'Your merchant password has been updated. Sign in with your new password.',
                style: TextStyle(color: AppTheme.muted, height: 1.4),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () {
                    Navigator.pop(context);
                    Navigator.pushReplacementNamed(context, '/login');
                  },
                  child: const Text('Go to Login'),
                ),
              ),
            ],
          ),
        ),
      );
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = userMessage(err);
      });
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
        color: Colors.white,
        child: Stack(
          children: [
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
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                      const SizedBox(height: 20),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: IconButton(
                          onPressed:
                              _loading ? null : () => Navigator.pop(context),
                          icon: const Icon(Icons.arrow_back_rounded),
                          style: IconButton.styleFrom(
                            backgroundColor: AppTheme.primarySoft,
                            foregroundColor: AppTheme.primary,
                            padding: const EdgeInsets.all(12),
                          ),
                        ),
                      ),
                      const SizedBox(height: 32),
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: AppTheme.primarySoft,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: const Icon(
                            Icons.lock_reset_rounded,
                            size: 56,
                            color: AppTheme.primary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 32),
                      Text(
                        'Reset Password',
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
                        _codeSent
                            ? 'Enter the verification code and choose a new merchant password.'
                            : 'Enter your registered phone number and we will send a reset code.',
                        style: GoogleFonts.inter(
                          fontSize: 15,
                          color: AppTheme.muted,
                          height: 1.5,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 48),
                      SlideUpItem(
                        index: 0,
                        child: TextFormField(
                          controller: _phoneCtrl,
                          keyboardType: TextInputType.phone,
                          enabled: !_codeSent && !_loading,
                          decoration: const InputDecoration(
                            labelText: 'Phone Number',
                            hintText: 'Enter your registered phone',
                            prefixIcon: Icon(Icons.phone_iphone_rounded),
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
                      ),
                      if (_codeSent) ...[
                        const SizedBox(height: 20),
                        SlideUpItem(
                          index: 1,
                          child: TextFormField(
                            controller: _codeCtrl,
                            keyboardType: TextInputType.number,
                            textInputAction: TextInputAction.next,
                            maxLength: 6,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 8,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Verification Code',
                              hintText: '000000',
                              counterText: '',
                              prefixIcon: Icon(Icons.verified_user_outlined),
                            ),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Enter the verification code';
                              }
                              if (value.trim().length != 6) {
                                return 'Code must be 6 digits';
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(height: 20),
                        SlideUpItem(
                          index: 2,
                          child: TextFormField(
                            controller: _passwordCtrl,
                            obscureText: _obscurePassword,
                            textInputAction: TextInputAction.next,
                            decoration: InputDecoration(
                              labelText: 'New Password',
                              prefixIcon:
                                  const Icon(Icons.lock_outline_rounded),
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _obscurePassword
                                      ? Icons.visibility_rounded
                                      : Icons.visibility_off_rounded,
                                  size: 20,
                                ),
                                onPressed: () {
                                  setState(() {
                                    _obscurePassword = !_obscurePassword;
                                  });
                                },
                              ),
                            ),
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return 'Enter a new password';
                              }
                              if (value.length < 6) {
                                return 'Password must be at least 6 characters';
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(height: 20),
                        SlideUpItem(
                          index: 3,
                          child: TextFormField(
                            controller: _confirmPasswordCtrl,
                            obscureText: _obscureConfirmPassword,
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => _resetPassword(),
                            decoration: InputDecoration(
                              labelText: 'Confirm Password',
                              prefixIcon:
                                  const Icon(Icons.lock_outline_rounded),
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _obscureConfirmPassword
                                      ? Icons.visibility_rounded
                                      : Icons.visibility_off_rounded,
                                  size: 20,
                                ),
                                onPressed: () {
                                  setState(() {
                                    _obscureConfirmPassword =
                                        !_obscureConfirmPassword;
                                  });
                                },
                              ),
                            ),
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return 'Confirm your password';
                              }
                              if (value != _passwordCtrl.text) {
                                return 'Passwords do not match';
                              }
                              return null;
                            },
                          ),
                        ),
                      ],
                      if (!_codeSent) ...[
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                onTap: () => setState(() => _channel = 'whatsapp'),
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                                  decoration: BoxDecoration(
                                    color: _channel == 'whatsapp'
                                        ? const Color(0xFF25D366).withValues(alpha: 0.12)
                                        : Colors.grey.withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: _channel == 'whatsapp'
                                          ? const Color(0xFF25D366)
                                          : Colors.transparent,
                                      width: 1.5,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.chat_bubble_outline,
                                        size: 18,
                                        color: _channel == 'whatsapp'
                                            ? const Color(0xFF25D366)
                                            : Colors.grey[700],
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        'WhatsApp',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: _channel == 'whatsapp'
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: _channel == 'whatsapp'
                                              ? const Color(0xFF075E54)
                                              : Colors.grey[700],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: InkWell(
                                onTap: () => setState(() => _channel = 'sms'),
                                borderRadius: BorderRadius.circular(12),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                                  decoration: BoxDecoration(
                                    color: _channel == 'sms'
                                        ? AppTheme.primary.withValues(alpha: 0.12)
                                        : Colors.grey.withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: _channel == 'sms'
                                          ? AppTheme.primary
                                          : Colors.transparent,
                                      width: 1.5,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.sms_outlined,
                                        size: 18,
                                        color: _channel == 'sms'
                                            ? AppTheme.primary
                                            : Colors.grey[700],
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        'SMS',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: _channel == 'sms'
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: _channel == 'sms'
                                              ? AppTheme.primary
                                              : Colors.grey[700],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 24),
                      SlideUpItem(
                        index: 4,
                        child: ElevatedButton(
                          onPressed: _loading
                              ? null
                              : (_codeSent ? _resetPassword : _requestOtp),
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 18),
                            elevation: 4,
                            shadowColor:
                                AppTheme.primary.withValues(alpha: 0.3),
                          ),
                          child: _loading
                              ? const CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 3,
                                )
                              : Text(
                                  _codeSent
                                      ? 'Reset Password'
                                      : 'Send Reset Code',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                        ),
                      ),
                      if (_codeSent) ...[
                        const SizedBox(height: 16),
                        Center(
                          child: _resendCountdown > 0
                              ? Text(
                                  'Resend code in $_resendCountdown seconds',
                                  style: const TextStyle(color: AppTheme.muted),
                                )
                              : Wrap(
                                  alignment: WrapAlignment.center,
                                  spacing: 12,
                                  runSpacing: 6,
                                  children: [
                                    TextButton.icon(
                                      onPressed: _loading
                                          ? null
                                          : () => _requestOtp(isResend: true, channel: 'whatsapp'),
                                      icon: const Icon(
                                        Icons.chat_bubble_outline,
                                        size: 16,
                                        color: Color(0xFF25D366),
                                      ),
                                      label: const Text(
                                        'Resend via WhatsApp',
                                        style: TextStyle(
                                          color: Color(0xFF075E54),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    TextButton.icon(
                                      onPressed: _loading
                                          ? null
                                          : () => _requestOtp(isResend: true, channel: 'sms'),
                                      icon: const Icon(
                                        Icons.sms_outlined,
                                        size: 16,
                                        color: AppTheme.primary,
                                      ),
                                      label: const Text(
                                        'Resend via SMS',
                                        style: TextStyle(
                                          color: AppTheme.primary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 20),
                        _MessageBox(
                          message: _error!,
                          color: AppTheme.error,
                          backgroundColor: AppTheme.errorLight,
                          icon: Icons.error_outline_rounded,
                        ),
                      ],
                      if (_success != null) ...[
                        const SizedBox(height: 20),
                        _MessageBox(
                          message: _success!,
                          color: AppTheme.success,
                          backgroundColor: AppTheme.successLight,
                          icon: Icons.check_circle_outline_rounded,
                        ),
                      ],
                      const SizedBox(height: 32),
                      Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Text(
                            'Remember your password?',
                            style: TextStyle(color: AppTheme.muted),
                          ),
                          TextButton(
                            onPressed: _loading
                                ? null
                                : () => Navigator.pushReplacementNamed(
                                      context,
                                      '/login',
                                    ),
                            child: const Text(
                              'Sign In',
                              style: TextStyle(fontWeight: FontWeight.w900),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
          ],
        ),
      ),
    );
  }
}

class _MessageBox extends StatelessWidget {
  const _MessageBox({
    required this.message,
    required this.color,
    required this.backgroundColor,
    required this.icon,
  });

  final String message;
  final Color color;
  final Color backgroundColor;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: color,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
