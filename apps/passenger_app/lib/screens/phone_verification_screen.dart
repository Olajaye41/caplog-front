import 'package:core/api_client.dart';
import 'package:core/user_message.dart';
import 'package:core/logging/flutter_logger.dart';
import 'package:core/theme.dart';
import 'package:core/utils/safe_map.dart';
import 'package:flutter/material.dart';

import '../api_config.dart';
import 'package:core/ui_primitives.dart';

class PassengerPhoneVerificationScreen extends StatefulWidget {
  const PassengerPhoneVerificationScreen({super.key});

  @override
  State<PassengerPhoneVerificationScreen> createState() =>
      _PassengerPhoneVerificationScreenState();
}

class _PassengerPhoneVerificationScreenState
    extends State<PassengerPhoneVerificationScreen> {
  final _formKey = GlobalKey<FormState>();
  final _phoneCtrl = TextEditingController();
  bool _sending = false;
  String _channel = 'whatsapp';
  String? _error;
  String? _name;
  String? _email;
  String? _password;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final args = safeMap(ModalRoute.of(context)?.settings.arguments);
    _name = (args['name'] as String?)?.trim();
    _email = (args['email'] as String?)?.trim();
    _password = args['password'] as String?;
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _sendOtp(String channel) async {
    if (!_formKey.currentState!.validate() || _sending) return;

    final phone = _phoneCtrl.text.trim();

    setState(() {
      _sending = true;
      _error = null;
    });

    try {
      final api = ApiClient(baseUrl: apiBase);
      await api.post('/passenger/otp/request', {
        'phone': phone,
        'channel': channel, // 'sms' or 'whatsapp'
      });

      if (!mounted) return;
      Navigator.pushReplacementNamed(
        context,
        '/onboarding-otp',
        arguments: {
          'phone': phone,
          'channel': channel,
          if (_name != null) 'name': _name,
          if (_email != null) 'email': _email,
          if (_password != null) 'password': _password,
        },
      );
    } catch (e, stack) {
      if (!mounted) return;
      final errorMessage = userMessage(e);
      await FlutterLogger.logError(
        'Passenger phone verification request failed',
        details: {
          'phone': phone,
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
          _sending = false;
        });
      }
    }
  }

  Future<void> _handleSubmit() async {
    if (!_formKey.currentState!.validate() || _sending) return;
    await _sendOtp(_channel);
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      appBar: AppBar(
        title: const Text('Verify your phone'),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Add your phone number',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 8),
              Text(
                'We use this to send you trip updates and verify your account.',
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: Colors.grey[600]),
              ),
              const SizedBox(height: 24),
              Form(
                key: _formKey,
                child: TextFormField(
                  controller: _phoneCtrl,
                  keyboardType: TextInputType.phone,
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
              ),
               const SizedBox(height: 16),
              // Delivery Channel Selection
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
              const SizedBox(height: 24),
              if (_error != null) ...[
                Text(
                  _error!,
                  style: const TextStyle(color: Colors.red, fontSize: 13),
                ),
                const SizedBox(height: 8),
              ],
              ElevatedButton(
                onPressed: _sending ? null : _handleSubmit,
                child: _sending
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Verify phone number'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
