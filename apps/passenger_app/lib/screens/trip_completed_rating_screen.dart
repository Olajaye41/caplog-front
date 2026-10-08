import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/services/polling.dart';
import 'package:core/theme.dart';
import 'package:core/user_message.dart';
import 'package:core/utils/route_args_reader.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api_config.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/utils/media_url.dart';

class TripCompletedRatingScreen extends StatefulWidget {
  final ApiClient? apiClient;
  const TripCompletedRatingScreen({super.key, this.apiClient});

  @override
  State<TripCompletedRatingScreen> createState() =>
      _TripCompletedRatingScreenState();
}

class _TripCompletedRatingScreenState extends State<TripCompletedRatingScreen>
    with WidgetsBindingObserver {
  ApiClient _apiClient(String? token) =>
      widget.apiClient ?? ApiClient(baseUrl: apiBase, authToken: token);
  static const _transferAccountName = 'CAPLOG DELIVERIES LIMITED';
  static const _transferAccountNumber = '4005327831';
  static const _transferBankName = 'Monie Point MFB';
  TripCompletionData? _data;
  String? _selectedPaymentId;
  PaymentMethodType _selectedPaymentType = PaymentMethodType.card;
  List<PaymentMethodOption> _paymentMethods = const [];
  bool _loadingPayments = false;
  String? _paymentsError;
  bool _processingPayment = false;
  String? _paymentStatusMessage;
  bool _paymentCompleted = false;
  String? _paymentSuccessLabel;
  PaymentMethodType _paymentSuccessType = PaymentMethodType.card;
  bool _paymentFailed = false;
  Poller<Map<String, dynamic>>? _cashPoller;
  bool _initialPaymentTriggered = false;
  bool _awaitingExternalConfirmation = false;
  String? _pendingPaymentReference;
  bool _transferUserConfirmed = false;
  int _rating = 0;
  final Set<String> _tags = <String>{};
  final TextEditingController _feedbackController = TextEditingController();
  final TextEditingController _promoController = TextEditingController();
  final bool _promoApplying = false;
  String? _promoMessage;

  bool get _isTransferSelected =>
      (_selectedPaymentId ?? '').toLowerCase().contains('transfer');

  String? _normalizedPaymentMethodId(String? id) {
    if (id == null) return null;
    final lower = id.toLowerCase();
    if (lower.contains('cash_transfer')) return 'cash_transfer';
    if (lower.contains('cash_atm')) return 'cash_atm';
    if (lower.contains('cash')) return 'cash';
    return id;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_awaitingExternalConfirmation &&
          _pendingPaymentReference != null &&
          !_processingPayment &&
          !_paymentCompleted) {
        _confirmExternalPayment();
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_data != null) return;
    final args = ModalRoute.of(context)?.settings.arguments;
    final parsed = TripCompletionData.fromRouteArgs(args);
    _data = parsed;
    final paymentStatus = (parsed.paymentStatus ?? '').toLowerCase();
    if (paymentStatus == 'succeeded' || paymentStatus == 'paid') {
      _paymentCompleted = true;
      _paymentSuccessLabel = 'Payment completed';
    }
    _paymentMethods = parsed.paymentMethods;
    final defaultMethod = _paymentMethods.isEmpty
        ? null
        : _paymentMethods.firstWhere(
            (method) => method.isDefault,
            orElse: () => _paymentMethods.first,
          );
    final preferredType = parsed.selectedPaymentType ?? defaultMethod?.type;
    _selectedPaymentType =
        _resolveInitialType(preferredType, parsed.paymentMethods);
    final preferredId = parsed.selectedPaymentMethodId;
    if (_selectedPaymentType == PaymentMethodType.cash) {
      final preferredCash = preferredId != null &&
          preferredId.toLowerCase().contains('cash');
      _selectedPaymentId = preferredCash ? preferredId : 'cash';
    } else if (preferredId != null) {
      if (preferredId == PaymentMethodOption.paystackOpenId) {
        _selectedPaymentId = preferredId;
      } else {
        final matching =
            _paymentMethods.where((method) => method.id == preferredId).toList();
        if (matching.isNotEmpty) {
          _selectedPaymentId = matching.first.id;
        } else if (_paymentMethods.isNotEmpty) {
          _selectedPaymentId = _paymentMethods.first.id;
        } else {
          _selectedPaymentId = null;
        }
      }
    } else {
      final matching = _paymentMethods
          .where((method) => method.type == _selectedPaymentType)
          .toList();
      if (matching.isNotEmpty) {
        _selectedPaymentId = matching.first.id;
      } else if (_paymentMethods.isNotEmpty) {
        _selectedPaymentId = _paymentMethods.first.id;
      } else {
        _selectedPaymentId = null;
      }
    }
    _loadSavedPaymentMethods();
    _startPaymentIfNeeded();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cashPoller?.stop();
    _feedbackController.dispose();
    _promoController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data == null) {
      return const ResponsiveScaffold(body: Center(child: CircularProgressIndicator()));
    }
    final methods =
        _paymentMethods.isNotEmpty ? _paymentMethods : data.paymentMethods;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _exitHome();
      },
      child: ResponsiveScaffold(
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.close, color: AppTheme.text),
            tooltip: 'Close & Return Home',
            onPressed: _exitHome,
          ),
        ),
        body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            _CompletionHero(title: data.title, subtitle: data.subtitle),
            const SizedBox(height: 24),
            _SummaryCard(summary: data.summary),
            if (!_paymentCompleted) ...[
              const SizedBox(height: 16),
              _PromoInput(
                controller: _promoController,
                isApplying: _promoApplying,
                message: _promoMessage,
                onApply: () {
                  setState(() {
                    _promoMessage = null;
                  });
                  _retryPaymentIfFailed();
                },
              ),
            ],
            const SizedBox(height: 16),
            ..._buildDeliveryProofSection(data.deliveryPhotoUrl),
            if (data.driverPhone != null && data.driverPhone!.trim().isNotEmpty) ...[
              _DriverContactInfo(phone: data.driverPhone!),
              const SizedBox(height: 20),
            ],
            if (_paymentCompleted)
              _PaymentStatusTag(
                label: _paymentSuccessLabel ??
                      _labelForMethodId(_selectedPaymentId),
                  type: _paymentSuccessType,
                )
              else if (_paymentFailed)
                _PaymentMethodCard(
                  methods: methods,
                  selectedId: _selectedPaymentId,
                  selectedType: _selectedPaymentType,
                  isLoading: _loadingPayments,
                  errorMessage: _paymentsError,
                  statusMessage: _paymentStatusMessage,
                  onSelectType: (type) {
                    setState(() {
                      _selectedPaymentType = type;
                      if (type == PaymentMethodType.cash) {
                        final current = _selectedPaymentId;
                        final keepTransfer = current != null &&
                            current.toLowerCase().contains('cash_transfer');
                        _selectedPaymentId = keepTransfer ? current : 'cash_atm';
                        _transferUserConfirmed = !keepTransfer;
                      } else {
                        final matches = methods
                            .where((method) => method.type == type)
                            .toList();
                        _selectedPaymentId =
                            matches.isNotEmpty ? matches.first.id : null;
                      }
                    });
                    _retryPaymentIfFailed();
                  },
                  onSelectMethod: (value) {
                    setState(() {
                      _selectedPaymentId = value;
                      if (!value.toString().toLowerCase().contains('transfer')) {
                        _transferUserConfirmed = true;
                      } else {
                        _transferUserConfirmed = false;
                      }
                    });
                    _retryPaymentIfFailed();
                  },
                  onAddPaymentMethod: _openPaymentMethods,
                  onRetry: _loadSavedPaymentMethods,
                )
              else if (_awaitingExternalConfirmation &&
                  _paymentStatusMessage != null)
                _PaymentPendingNotice(
                  message: _paymentStatusMessage!,
                  actionLabel: _paymentFailed ? 'Check again' : 'Confirm payment',
                  onAction: _confirmExternalPayment,
                )
              else if (_paymentStatusMessage != null)
                _PaymentPendingNotice(message: _paymentStatusMessage!),
              if (!_paymentCompleted && _isTransferSelected) ...[
                _TransferDetailsCard(
                  accountName: _transferAccountName,
                  accountNumber: _transferAccountNumber,
                  bankName: _transferBankName,
                ),
                if (!_processingPayment && !_transferUserConfirmed && (_paymentStatusMessage == null || _paymentFailed)) ...[
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () {
                      setState(() {
                        _transferUserConfirmed = true;
                        _paymentFailed = false;
                        _paymentStatusMessage = null;
                      });
                      _startPaymentFlow();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.secondary,
                      foregroundColor: AppTheme.primaryDark,
                    ),
                    child: const Text('Transfer Complete'),
                  ),
                ],
                const SizedBox(height: 20),
              ],
              const SizedBox(height: 20),
              _RatingCard(
                driverName: data.driverName,
                driverAvatar: data.driverAvatar,
                driverVerified: data.driverVerified,
                compliments: data.compliments,
                rating: _rating,
                selectedTags: _tags,
                feedbackController: _feedbackController,
                onRate: (value) => setState(() => _rating = value),
                onToggleTag: (tag) => setState(() {
                  if (_tags.contains(tag)) {
                    _tags.remove(tag);
                  } else {
                    _tags.add(tag);
                  }
                }),
              ),
              const SizedBox(height: 20),
              _MarketplaceCrossSellCard(
                onBrowse: () {
                  Navigator.of(context).pushNamedAndRemoveUntil('/merchants', (route) => false);
                },
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: (_processingPayment || !_paymentCompleted)
                    ? null
                    : () => _submit(data),
                child: _processingPayment
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(Colors.white),
                        ),
                      )
                    : const Text('Submit & Return Home'),
              ),
              if (!_paymentCompleted) ...[
                const SizedBox(height: 12),
                TextButton(
                  onPressed: _exitHome,
                  child: const Text(
                    'Return to Home',
                    style: TextStyle(
                      color: AppTheme.muted,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

void _exitHome() {
    _stopCashConfirmationPoller();
    if (mounted) {
      Navigator.of(context).pushNamedAndRemoveUntil('/home', (route) => false);
    }
  }

  Future<void> _submit(TripCompletionData data) async {
    if (data.rideId == null) return;

    final api = _apiClient(context.read<AuthStore>().token);

    setState(() => _processingPayment = true);
    try {
      await _maybeSubmitRating(
        api,
        data.rideId,
        _rating,
        _tags,
        _feedbackController.text.trim(),
      );
      if (mounted) {
        Navigator.of(context).pushNamedAndRemoveUntil('/home', (route) => false);
      }
    } finally {
      if (mounted) {
        setState(() => _processingPayment = false);
      }
    }
  }

  void _startPaymentIfNeeded() {
    if (_paymentCompleted || _initialPaymentTriggered || _data?.rideId == null) return;
    _initialPaymentTriggered = true;
    if (_isTransferSelected && !_transferUserConfirmed) return;
    _startPaymentFlow();
  }

  void _retryPaymentIfFailed() {
    if (!_paymentFailed || _processingPayment) return;
    if (_isTransferSelected && !_transferUserConfirmed) return;
    _startPaymentFlow();
  }

  Future<void> _startPaymentFlow() async {
    _stopCashConfirmationPoller();
    final data = _data;
    final token = context.read<AuthStore>().token;
    if (data?.rideId == null || token == null) return;

    setState(() {
      _processingPayment = true;
      _paymentStatusMessage = null;
      _paymentCompleted = false;
      _paymentFailed = false;
      _awaitingExternalConfirmation = false;
      _pendingPaymentReference = null;
      _paymentSuccessLabel = null;
      _paymentSuccessType = _selectedPaymentType;
    });

    final api = _apiClient(token);

    try {
      final methodId = _normalizedPaymentMethodId(_selectedPaymentId);
      final promoCode = _promoController.text.trim();
      final response = await api.post(
        '/rides/${data!.rideId}/checkout',
        {
          'payment_method_id': methodId,
          if (promoCode.isNotEmpty) 'promo_code': promoCode,
        },
      );

      if (!mounted) return;

      if (response is Map && response['payment_methods'] is List) {
        _applyLoadedPaymentMethods(
          _parsePaymentMethodsResponse({'methods': response['payment_methods']}),
        );
      }

      if (response is Map &&
          response['payment_status']?.toString() ==
              'awaiting_driver_confirmation') {
        setState(() {
          _paymentStatusMessage =
              'Waiting for rider to confirm POS payment.';
          _processingPayment = false;
        });
        _startCashConfirmationPoller();
        return;
      }

      if (response is Map && response['requires_action'] == true) {
        final url = response['authorization_url']?.toString();
        final reference = response['payment_reference']?.toString() ??
            response['reference']?.toString();
        if (url != null) {
          try {
            final uri = Uri.parse(url);
            bool launched = false;
            try {
              launched = await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
            } catch (_) {
              launched = false;
            }
            if (!launched) {
              await launchUrl(uri, mode: LaunchMode.externalApplication);
            }
          } catch (e) {
            debugPrint('Failed to launch URL: $e');
          }
        }
        setState(() {
          _awaitingExternalConfirmation = true;
          _pendingPaymentReference = reference;
          _paymentStatusMessage =
              'Complete payment in Paystack, then tap Confirm payment.';
          _processingPayment = false;
        });
        return;
      } else if (response is Map &&
          response['payment_status']?.toString() == 'failed') {
        setState(() {
          _paymentStatusMessage =
              (response['message'] ?? 'Payment failed').toString();
          _paymentFailed = true;
          _processingPayment = false;
        });
        return;
      }

      setState(() {
        _paymentCompleted = true;
        _paymentFailed = false;
        _paymentSuccessLabel = _labelForMethodId(_selectedPaymentId);
        _paymentSuccessType = _selectedPaymentType;
      });
      _stopCashConfirmationPoller();
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _paymentStatusMessage = userMessage(err);
        _paymentFailed = true;
      });
      _stopCashConfirmationPoller();
    } finally {
      if (mounted) {
        setState(() => _processingPayment = false);
      }
    }
  }

  Future<void> _confirmExternalPayment() async {
    final data = _data;
    final token = context.read<AuthStore>().token;
    if (data?.rideId == null || token == null) return;
    final reference = _pendingPaymentReference;
    if (reference == null || reference.isEmpty) return;

    setState(() {
      _processingPayment = true;
      _paymentStatusMessage = 'Confirming payment…';
    });

    final api = _apiClient(token);
    try {
      final confirm = await api.post(
        '/rides/${data!.rideId}/payment/confirm',
        {'reference': reference},
      );
      if (!mounted) return;

      if (confirm is Map && confirm['payment_methods'] is List) {
        _applyLoadedPaymentMethods(
          _parsePaymentMethodsResponse({'methods': confirm['payment_methods']}),
        );
      }

      final ok =
          confirm is Map && (confirm['payment_status']?.toString() == 'succeeded');
      if (!ok) {
        setState(() {
          _paymentStatusMessage =
              (confirm is Map && confirm['message'] != null)
                  ? confirm['message'].toString()
                  : 'Payment not confirmed yet';
          _paymentFailed = true;
          _awaitingExternalConfirmation = true;
        });
        _stopCashConfirmationPoller();
        return;
      }

      setState(() {
        _paymentCompleted = true;
        _paymentFailed = false;
        _awaitingExternalConfirmation = false;
        _paymentSuccessLabel = _labelForMethodId(_selectedPaymentId);
        _paymentSuccessType = _selectedPaymentType;
      });
      _stopCashConfirmationPoller();
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _paymentStatusMessage = 'Payment not confirmed yet';
        _paymentFailed = true;
        _awaitingExternalConfirmation = true;
      });
      _stopCashConfirmationPoller();
    } finally {
      if (mounted) {
        setState(() => _processingPayment = false);
      }
    }
  }

  void _startCashConfirmationPoller() {
    if (_cashPoller != null) return;
    final token = context.read<AuthStore>().token;
    final rideId = _data?.rideId;
    if (token == null || rideId == null) return;

    final api = _apiClient(token);
    _cashPoller = Poller<Map<String, dynamic>>(
      interval: const Duration(seconds: 5),
      fn: () async {
        final response = await api.get('/rides/$rideId');
        if (response is Map<String, dynamic>) {
          return response;
        }
        if (response is Map) {
          return response.map((key, value) => MapEntry(key.toString(), value));
        }
        return const <String, dynamic>{};
      },
      onData: (payload) {
        if (!mounted) return;
        final rideRaw = payload['ride'];
        final ride = rideRaw is Map
            ? rideRaw.map((key, value) => MapEntry(key.toString(), value))
            : null;
        if (ride == null) return;
        final paymentStatus = ride['payment_status']?.toString();
        final rideStatus = ride['status']?.toString();
        if (paymentStatus == 'succeeded' || rideStatus == 'completed') {
          setState(() {
            _paymentCompleted = true;
            _paymentFailed = false;
            _paymentStatusMessage = null;
            _paymentSuccessLabel = _labelForMethodId(_selectedPaymentId);
            _paymentSuccessType = _selectedPaymentType;
          });
          _stopCashConfirmationPoller();
          return;
        }
        if (paymentStatus == 'failed') {
          setState(() {
            _paymentFailed = true;
            _paymentCompleted = false;
            _paymentStatusMessage =
                (ride['payment_failed_reason'] ?? 'Payment failed').toString();
          });
          _stopCashConfirmationPoller();
        }
      },
    );
    _cashPoller?.start(runImmediately: true);
  }

  void _stopCashConfirmationPoller() {
    _cashPoller?.stop();
    _cashPoller = null;
  }

  Future<void> _maybeSubmitRating(
    ApiClient api,
    String? rideId,
    int rating,
    Set<String> tags,
    String feedback,
  ) async {
    if (rideId == null || rating <= 0) return;
    final ratingToSend = rating.clamp(1, 5);
    try {
      await api.post('/rides/rate', {
        'ride_id': rideId,
        'rating': ratingToSend,
        'tags': tags.toList(),
        if (feedback.isNotEmpty) 'feedback': feedback,
      });
    } catch (err) {
      debugPrint('Rating submission failed: $err');
    }
  }

  List<Widget> _buildDeliveryProofSection(String? deliveryPhotoUrl) {
    final resolvedProof = _resolveMediaUrl(deliveryPhotoUrl);
    if (resolvedProof != null) {
      return [
        _DeliveryProofSection(photoUrl: resolvedProof),
        const SizedBox(height: 20),
      ];
    }
    return const [];
  }

  String _labelForMethodId(String? id) {
    if (id == null) {
      return _selectedPaymentType == PaymentMethodType.cash
          ? 'POS'
          : 'Card payment';
    }
    if (id == 'cash') return 'POS';
    if (id.toLowerCase().contains('cash_transfer')) return 'Transfer';
    if (id.toLowerCase().contains('cash_atm')) return 'ATM Card';
    if (id == PaymentMethodOption.paystackOpenId) {
      return 'Paystack checkout';
    }
    final methods = _paymentMethods.isNotEmpty
        ? _paymentMethods
        : _data?.paymentMethods ?? const [];
    for (final method in methods) {
      if (method.id == id) {
        return method.title;
      }
    }
    return 'Card payment';
  }

  PaymentMethodType _resolveInitialType(
    PaymentMethodType? preferred,
    List<PaymentMethodOption> methods,
  ) {
    final hasCard =
        methods.any((method) => method.type == PaymentMethodType.card);
    if (preferred == PaymentMethodType.card && hasCard) {
      return PaymentMethodType.card;
    }
    if (preferred == PaymentMethodType.cash) return PaymentMethodType.cash;
    if (hasCard) return PaymentMethodType.card;
    return PaymentMethodType.cash;
  }

  void _openPaymentMethods() {
    Navigator.of(context)
        .pushNamed('/payments')
        .then((_) => _loadSavedPaymentMethods());
  }

  Future<void> _loadSavedPaymentMethods() async {
    final token = context.read<AuthStore>().token;
    if (token == null) return;
    setState(() {
      _loadingPayments = true;
      _paymentsError = null;
    });
    final api = _apiClient(token);
    try {
      final response = await api.get('/passenger/payments');
      if (!mounted) return;
      final methods = _parsePaymentMethodsResponse(response);
      _applyLoadedPaymentMethods(methods);
    } catch (err) {
      if (!mounted) return;
      setState(() => _paymentsError = userMessage(err));
    } finally {
      if (mounted) {
        setState(() => _loadingPayments = false);
      }
    }
  }

  void _applyLoadedPaymentMethods(List<PaymentMethodOption> methods) {
    final normalized = PaymentMethodOption.normalizeList(methods);
    if (normalized.isEmpty) {
      setState(() {
        _paymentMethods = normalized;
        _selectedPaymentType = PaymentMethodType.cash;
        _selectedPaymentId = 'cash';
        _paymentsError = null;
      });
      return;
    }

    var nextType = _selectedPaymentType;
    var nextId = _selectedPaymentId;

    if (nextType != PaymentMethodType.cash) {
      final exists = normalized.any((method) => method.id == nextId);
      if (!exists) {
        nextId = normalized.first.id;
        nextType = PaymentMethodType.card;
      }
    } else {
      final keepCash = nextId != null && nextId.toLowerCase().contains('cash');
      nextId = keepCash ? nextId : 'cash';
    }

    setState(() {
      _paymentMethods = normalized;
      _selectedPaymentType = nextType;
      _selectedPaymentId = nextId;
      _paymentsError = null;
    });
  }

  List<PaymentMethodOption> _parsePaymentMethodsResponse(dynamic response) {
    if (response is! Map) return const [];
    final raw = response['methods'];
    if (raw is! List) return const [];
    final items = <PaymentMethodOption>[];
    for (final entry in raw) {
      if (entry is! Map) continue;
      final id = entry['id']?.toString() ?? 'method-${items.length}';
      final label = entry['label']?.toString() ?? 'Payment method';
      final type = PaymentMethodTypeX.fromString(entry['type']?.toString());
      final isDefault = entry['is_default'] == true;
      final subtitle = _subtitleForPayment(entry, type);
      items.add(
        PaymentMethodOption(
          id: id,
          title: label,
          subtitle: subtitle,
          type: type,
          isDefault: isDefault,
        ),
      );
    }
    return items;
  }

  String? _subtitleForPayment(
    Map<dynamic, dynamic> map,
    PaymentMethodType type,
  ) {
    final id = map['id']?.toString();
    if (id == PaymentMethodOption.paystackOpenId) {
      return 'Paystack open channel (card, bank transfer, USSD)';
    }
    switch (type) {
      case PaymentMethodType.card:
        final last4 = map['last4']?.toString();
        if (last4 != null && last4.isNotEmpty) {
          return '•••• $last4';
        }
        return 'Card payment';
      case PaymentMethodType.cash:
        return 'Pay rider in cash';
      case PaymentMethodType.wallet:
        return 'Wallet';
      case PaymentMethodType.other:
        return null;
    }
  }
}

class _CompletionHero extends StatelessWidget {
  const _CompletionHero({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    AppTheme.primary.withValues(alpha: 0.15),
                    AppTheme.primary.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(30),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.primary.withValues(alpha: 0.12),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: const Icon(
                Icons.check_circle_rounded,
                size: 44,
                color: AppTheme.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Text(
          title,
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(
            subtitle,
            style: const TextStyle(
              color: AppTheme.muted,
              fontSize: 15,
              height: 1.4,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.summary});

  final TripSummaryData summary;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
      decoration: _surfaceDecoration,
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 4,
                height: 18,
                decoration: BoxDecoration(
                  color: AppTheme.primary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                summary.title,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                  color: AppTheme.text,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          ...summary.rows.map(
            (row) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      row.label,
                      style: TextStyle(
                        color: AppTheme.muted,
                        fontSize: 14,
                        fontWeight:
                            row.emphasize ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ),
                  Text(
                    row.value,
                    style: TextStyle(
                      color: AppTheme.text,
                      fontWeight:
                          row.emphasize ? FontWeight.w700 : FontWeight.w600,
                      fontSize: row.emphasize ? 17 : 15,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                summary.totalLabel,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.text,
                ),
              ),
              Text(
                summary.totalValue,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DeliveryProofSection extends StatelessWidget {
  const _DeliveryProofSection({required this.photoUrl});

  final String photoUrl;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: _surfaceDecoration,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Delivery proof',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: AspectRatio(
              aspectRatio: 4 / 3,
              child: Image.network(
                photoUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const _EmptyProof(),
                loadingBuilder: (ctx, child, progress) {
                  if (progress == null) return child;
                  return const Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DriverContactInfo extends StatelessWidget {
  const _DriverContactInfo({required this.phone});

  final String phone;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: _surfaceDecoration,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(Icons.call, color: AppTheme.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Rider contact',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  phone,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyProof extends StatelessWidget {
  const _EmptyProof();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.primarySoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: const Center(
        child: Icon(Icons.photo_library_outlined, color: AppTheme.muted),
      ),
    );
  }
}

String? _resolveMediaUrl(String? raw) => resolveMediaUrl(raw, baseUrl: apiBase);

class _PaymentStatusTag extends StatelessWidget {
  const _PaymentStatusTag({
    required this.label,
    required this.type,
  });

  final String label;
  final PaymentMethodType type;

  @override
  Widget build(BuildContext context) {
    final icon = type == PaymentMethodType.cash
        ? Icons.attach_money_rounded
        : Icons.check_circle_outline;
    final normalized = label.toLowerCase();
    final text = type == PaymentMethodType.cash
        ? (normalized.contains('transfer')
            ? 'Transfer recorded'
            : 'POS payment recorded')
        : (normalized.contains('completed')
            ? 'Payment completed'
            : 'Payment made via $label');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: _surfaceDecoration,
      child: Row(
        children: [
          Icon(icon, color: AppTheme.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PaymentPendingNotice extends StatelessWidget {
  const _PaymentPendingNotice({
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: _surfaceDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.hourglass_top_rounded, color: AppTheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TransferDetailsCard extends StatelessWidget {
  const _TransferDetailsCard({
    required this.accountName,
    required this.accountNumber,
    required this.bankName,
  });

  final String accountName;
  final String accountNumber;
  final String bankName;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: _surfaceDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.primarySoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.account_balance_rounded,
                    size: 18, color: AppTheme.primary),
              ),
              const SizedBox(width: 12),
              const Text(
                'Transfer details',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                  color: AppTheme.text,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _DetailBlock(label: 'Account name', value: accountName),
          const SizedBox(height: 14),
          _DetailBlock(
            label: 'Account number',
            value: accountNumber,
            trailing: InkWell(
              onTap: () {
                Clipboard.setData(ClipboardData(text: accountNumber));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Account number copied to clipboard'),
                    duration: Duration(seconds: 2),
                  ),
                );
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppTheme.primarySoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.copy_rounded, size: 14, color: AppTheme.primary),
                    SizedBox(width: 4),
                    Text(
                      'Copy',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          _DetailBlock(label: 'Bank', value: bankName),
        ],
      ),
    );
  }
}

class _DetailBlock extends StatelessWidget {
  const _DetailBlock({
    required this.label,
    required this.value,
    this.trailing,
  });

  final String label;
  final String value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            color: AppTheme.muted,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                value,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.text,
                ),
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      ],
    );
  }
}

class _PaymentMethodCard extends StatelessWidget {
  const _PaymentMethodCard({
    required this.methods,
    required this.selectedId,
    required this.selectedType,
    required this.isLoading,
    required this.errorMessage,
    required this.statusMessage,
    required this.onSelectType,
    required this.onSelectMethod,
    required this.onAddPaymentMethod,
    required this.onRetry,
  });

  final List<PaymentMethodOption> methods;
  final String? selectedId;
  final PaymentMethodType selectedType;
  final bool isLoading;
  final String? errorMessage;
  final String? statusMessage;
  final ValueChanged<PaymentMethodType> onSelectType;
  final ValueChanged<String> onSelectMethod;
  final VoidCallback onAddPaymentMethod;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final cardMethods = selectedType == PaymentMethodType.card
        ? methods.where((method) => method.type == PaymentMethodType.card).toList()
        : const <PaymentMethodOption>[];

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: _surfaceDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Payment Method',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _PaymentTypeChip(
                label: 'Card',
                selected: selectedType == PaymentMethodType.card,
                onTap: () => onSelectType(PaymentMethodType.card),
              ),
              _PaymentTypeChip(
                label: 'POS',
                selected: selectedType == PaymentMethodType.cash,
                onTap: () => onSelectType(PaymentMethodType.cash),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (selectedType == PaymentMethodType.card) ...[
            if (isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (errorMessage != null)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    errorMessage!,
                    style: const TextStyle(color: Colors.redAccent),
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: onRetry,
                    child: const Text('Try Again'),
                  ),
                ],
              )
            else ...[
              if (statusMessage != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    statusMessage!,
                    style: const TextStyle(color: Colors.orange),
                  ),
                ),
              if (cardMethods.isEmpty)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'No saved cards yet. Pay with Paystack or add a new card.',
                      style: TextStyle(color: AppTheme.muted),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: onAddPaymentMethod,
                      child: const Text('Add Payment Method'),
                    ),
                  ],
                )
              else ...[
                  ...cardMethods.map(
                    (method) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _PaymentTile(
                        option: method,
                        selected: method.id == selectedId,
                        onTap: () => onSelectMethod(method.id),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: onAddPaymentMethod,
                      icon: const Icon(Icons.add),
                      label: const Text('Add Payment Method'),
                    ),
                  ),
                ],
            ],
          ] else ...[
            const Text(
              'Use POS to pay with an ATM card or bank transfer.',
              style: TextStyle(color: AppTheme.muted),
            ),
          ],
        ],
      ),
    );
  }
}

class _PaymentTypeChip extends StatelessWidget {
  const _PaymentTypeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: AppTheme.primarySoft,
      labelStyle: TextStyle(
        fontWeight: FontWeight.w600,
        color: selected ? AppTheme.primary : AppTheme.muted,
      ),
      backgroundColor: Colors.white,
      side: BorderSide(
        color: selected ? AppTheme.primary : const Color(0xFFE2E8F0),
      ),
    );
  }
}

class _PaymentTile extends StatelessWidget {
  const _PaymentTile({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final PaymentMethodOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final borderColor = selected ? AppTheme.primary : const Color(0xFFE2E8F0);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: borderColor, width: selected ? 2 : 1),
          color: selected ? AppTheme.primarySoft : Colors.white,
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.primarySoft,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(option.icon, color: AppTheme.primary),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    option.title,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (option.subtitle != null)
                    Text(
                      option.subtitle!,
                      style:
                          const TextStyle(color: AppTheme.muted, fontSize: 13),
                    ),
                ],
              ),
            ),
            Icon(
              selected ? Icons.check_circle : Icons.radio_button_unchecked,
              color: selected ? AppTheme.primary : AppTheme.muted,
            ),
          ],
        ),
      ),
    );
  }
}

class _RatingCard extends StatelessWidget {
  const _RatingCard({
    required this.driverName,
    required this.driverAvatar,
    required this.driverVerified,
    required this.compliments,
    required this.rating,
    required this.selectedTags,
    required this.feedbackController,
    required this.onRate,
    required this.onToggleTag,
  });

  final String driverName;
  final String? driverAvatar;
  final bool driverVerified;
  final List<String> compliments;
  final int rating;
  final Set<String> selectedTags;
  final TextEditingController feedbackController;
  final ValueChanged<int> onRate;
  final ValueChanged<String> onToggleTag;

  @override
  Widget build(BuildContext context) {
    final initials = driverName.isNotEmpty
        ? driverName
            .trim()
            .split(RegExp(r'\s+'))
            .take(2)
            .map((w) => w[0])
            .join()
        : '?';

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: _surfaceDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Stack(
                children: [
                  CircleAvatar(
                    radius: 30,
                    backgroundColor: AppTheme.primarySoft,
                    backgroundImage: driverAvatar != null
                        ? NetworkImage(driverAvatar!)
                        : null,
                    child: driverAvatar == null
                        ? Text(
                            initials.toUpperCase(),
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 18,
                              color: AppTheme.primary,
                            ),
                          )
                        : null,
                  ),
                  if (driverVerified)
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          color: AppTheme.success,
                          shape: BoxShape.circle,
                          border: Border.fromBorderSide(
                              BorderSide(color: Colors.white, width: 2)),
                        ),
                        child: const Icon(Icons.check, size: 10, color: Colors.white),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      driverName,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.text,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Rate your experience',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppTheme.muted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(
              5,
              (index) {
                final isSelected = index < rating;
                return GestureDetector(
                  onTap: () => onRate(index + 1),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutBack,
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: Icon(
                      isSelected
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      size: 42,
                      color: isSelected
                          ? const Color(0xFFFFB300)
                          : AppTheme.border,
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 24),
          const Text(
            'What went well?',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppTheme.text,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: compliments.map((tag) {
              final isSelected = selectedTags.contains(tag);
              return GestureDetector(
                onTap: () => onToggleTag(tag),
                child: AnimatedContainer(
                  duration: AppTheme.durationFast,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: isSelected ? AppTheme.primary : AppTheme.surfaceVariant,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected ? AppTheme.primary : AppTheme.borderLight,
                      width: 1.5,
                    ),
                    boxShadow: isSelected
                        ? [
                            BoxShadow(
                              color: AppTheme.primary.withValues(alpha: 0.25),
                              blurRadius: 8,
                              offset: const Offset(0, 4),
                            )
                          ]
                        : null,
                  ),
                  child: Text(
                    tag,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: isSelected ? Colors.white : AppTheme.muted,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 24),
          TextField(
            controller: feedbackController,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: 'Any other feedback? (optional)',
              hintStyle: const TextStyle(fontSize: 13, color: AppTheme.muted),
              fillColor: AppTheme.bg,
              filled: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ],
      ),
    );
  }
}


const BoxDecoration _surfaceDecoration = BoxDecoration(
  color: Colors.white,
  borderRadius: BorderRadius.all(Radius.circular(AppTheme.rXl)),
  boxShadow: AppTheme.shadowLg,
);

class TripCompletionData {
  TripCompletionData({
    required this.rideId,
    required this.title,
    required this.subtitle,
    required this.summary,
    required this.paymentMethods,
    required this.driverName,
    required this.driverAvatar,
    required this.compliments,
    this.driverVerified = false,
    this.selectedPaymentMethodId,
    this.selectedPaymentType,
    this.driverPhone,
    this.deliveryPhotoUrl,
    this.paymentStatus,
  });

  factory TripCompletionData.fromRouteArgs(dynamic raw) {
    final reader = RouteArgsReader(raw);
    final rideId = reader.string(['ride_id', 'ride.id', 'id']);
    final currency = reader.string([
          'currency_symbol',
          'currency',
          'ride.currency_symbol',
          'ride.currency'
        ]) ??
        '₦';
    final total = reader.number(['total', 'total_amount', 'ride.total', 'payment.total']);
    final summary = TripSummaryData.fromReader(reader, currency, total ?? 0.0);
    final paymentMethods = PaymentMethodOption.listFromArgs(reader);

    final driverNameRaw = reader.string([
      'driverName',
      'driver_name',
      'driver.full_name',
      'driver.name',
      'ride.driver.name',
    ]);
    final driverName = driverNameRaw ?? 'Your rider';
    final driverVerified = driverNameRaw != null;

    final driverAvatar = reader.string([
      'driver.photo',
      'driver.avatar',
      'ride.driver.avatar',
      'driver.profile_image',
    ]);

    final driverPhone = reader.string([
      'driverPhone',
      'driver_phone',
      'driver.contact',
      'driver.contact_number',
      'driver.mobile',
      'driver.mobile_number',
      'driver.phone',
      'ride.driver.phone',
    ]);

    final deliveryPhotoUrl = reader.string([
      'delivery_photo_url',
      'delivery_photo_path',
      'delivery_photo',
      'delivery_photo.url',
      'delivery_photo.path',
      'delivery_proof_url',
      'delivery_proof',
      'delivery_proof.url',
      'delivery_proof.path',
      'proof_image_url',
      'proof_image',
      'ride.delivery_photo_url',
      'ride.delivery_photo_path',
      'ride.delivery_photo',
      'ride.delivery_photo.url',
      'ride.delivery_photo.path',
      'ride.delivery_proof_url',
      'ride.delivery_proof_path',
      'ride.delivery_proof',
      'ride.delivery_proof.url',
      'ride.delivery_proof.path',
    ]);

    final selectedMethodId = reader.string([
      'payment_method_id',
      'payment_method',
      'payment.method',
      'ride.payment_method_id',
      'ride.payment_method',
      'ride.payment_method.id',
      'ride.payment.method',
    ]);
    final paymentTypeRaw = reader.string([
      'payment_type',
      'payment.method_type',
      'payment.method',
      'ride.payment_type',
      'ride.payment_method_type',
      'ride.payment_method',
    ]);
    final paymentChannel = reader.string([
      'payment_channel',
      'payment.channel',
      'ride.payment_channel',
      'ride.payment.channel',
    ]);
    final parsedType = PaymentMethodTypeX.fromString(paymentTypeRaw);
    PaymentMethodType? selectedType =
        parsedType == PaymentMethodType.other ? null : parsedType;
    String? resolvedMethodId = selectedMethodId;
    if (resolvedMethodId != null &&
        resolvedMethodId.toLowerCase().contains('cash')) {
      selectedType = PaymentMethodType.cash;
    }
    if (paymentChannel != null &&
        paymentChannel.toLowerCase().contains('paystack')) {
      selectedType = PaymentMethodType.card;
      resolvedMethodId = PaymentMethodOption.paystackOpenId;
    }
    if (paymentChannel != null &&
        paymentChannel.toLowerCase() == 'cash') {
      selectedType = PaymentMethodType.cash;
      resolvedMethodId ??= 'cash';
      if (resolvedMethodId != 'cash_transfer' && resolvedMethodId != 'cash_atm') {
        resolvedMethodId = 'cash';
      }
    }

    final compliments = _extractCompliments(reader);

    final paymentStatus = reader.string([
      'payment_status',
      'ride.payment_status',
      'payment.status',
    ]);

    return TripCompletionData(
      title: reader.string(['completion_title', 'status_text']) ??
          'Delivered with Integrity.',
      subtitle: reader.string(['completion_subtitle', 'status_subtitle']) ??
          'Fast. Tracked. Trusted.',
      summary: summary,
      paymentMethods: paymentMethods,
      driverName: driverName,
      driverAvatar: driverAvatar,
      driverVerified: driverVerified,
      compliments: compliments,
      selectedPaymentMethodId: resolvedMethodId,
      selectedPaymentType: selectedType,
      driverPhone: driverPhone,
      deliveryPhotoUrl: deliveryPhotoUrl,
      paymentStatus: paymentStatus,
      rideId: rideId,
    );
  }

  final String? rideId;
  final String title;
  final String subtitle;
  final TripSummaryData summary;
  final List<PaymentMethodOption> paymentMethods;
  final String driverName;
  final String? driverAvatar;
  final bool driverVerified;
  final List<String> compliments;
  final String? selectedPaymentMethodId;
  final PaymentMethodType? selectedPaymentType;
  final String? driverPhone;
  final String? deliveryPhotoUrl;
  final String? paymentStatus;
}

class TripSummaryData {
  TripSummaryData({
    required this.rows,
    required this.totalLabel,
    required this.totalValue,
  }) : title = 'Delivery Summary';

  factory TripSummaryData.fromReader(
      RouteArgsReader reader, String currency, double total) {
    final breakdownRows = _parseBreakdown(reader, currency);
    if (breakdownRows.isNotEmpty) {
      return TripSummaryData(
        rows: breakdownRows,
        totalLabel: reader.string(['total_label']) ?? 'Total',
        totalValue: _formatCurrency(total, currency),
      );
    }

    final base = reader.number(['base_fare', 'fare', 'pricing.base']);
    final distanceCharge = reader.number(['distance_fare', 'distance_charge', 'pricing.distance']);
    final distanceKm = reader.number(['distance_km', 'distance']);
    final discount = reader.number(['discount', 'promo_discount', 'pricing.discount']) ?? 0;

    final rows = <TripSummaryRow>[];
    if (base != null) {
      rows.add(TripSummaryRow(label: 'Base fare', value: _formatCurrency(base, currency)));
    }
    if (distanceKm != null) {
      rows.add(TripSummaryRow(
        label: 'Distance (${distanceKm.toStringAsFixed(1)} km)',
        value: distanceCharge != null ? _formatCurrency(distanceCharge, currency) : '--',
      ));
    }
    if (discount > 0) {
      rows.add(TripSummaryRow(
        label: 'Discount',
        value: '-${_formatCurrency(discount, currency)}',
      ));
    }

    return TripSummaryData(
      rows: rows,
      totalLabel: 'Total',
      totalValue: _formatCurrency(total, currency),
    );
  }

  final List<TripSummaryRow> rows;
  final String totalLabel;
  final String totalValue;
  final String title;

  static List<TripSummaryRow> _parseBreakdown(
      RouteArgsReader reader, String currency) {
    final rawList = reader.list([
      'fare_breakdown',
      'pricing.breakdown',
      'summary.items',
      'fare.items',
      'details.breakdown',
    ]);
    if (rawList == null) return const [];
    final rows = <TripSummaryRow>[];
    for (final item in rawList) {
      if (item is! Map) continue;
      final nested = RouteArgsReader(item);
      final label = nested.string(['label', 'title', 'name']);
      final value = nested.number(['amount', 'value', 'price']);
      if (label == null || value == null) continue;
      rows.add(
        TripSummaryRow(label: label, value: _formatCurrency(value, currency)),
      );
    }
    return rows;
  }
}

class TripSummaryRow {
  TripSummaryRow({
    required this.label,
    required this.value,
    this.emphasize = false,
  });

  final String label;
  final String value;
  final bool emphasize;
}

class PaymentMethodOption {
  const PaymentMethodOption({
    required this.id,
    required this.title,
    this.subtitle,
    this.type = PaymentMethodType.other,
    this.isDefault = false,
  });

  final String id;
  final String title;
  final String? subtitle;
  final PaymentMethodType type;
  final bool isDefault;

  static const String paystackOpenId = 'paystack-open-channel';
  static const PaymentMethodOption _paystackOpenEntry = PaymentMethodOption(
    id: paystackOpenId,
    title: 'Pay with Paystack',
    subtitle: 'Paystack open channel (card, bank transfer, USSD)',
    type: PaymentMethodType.card,
    isDefault: true,
  );

  static List<PaymentMethodOption> normalizeList(
      List<PaymentMethodOption> items) {
    final cardMethods = items
        .where((method) =>
            method.type == PaymentMethodType.card &&
            method.id != paystackOpenId)
        .toList();
    final cashMethods = items
        .where((method) => method.type == PaymentMethodType.cash)
        .toList();
    return [_paystackOpenEntry, ...cardMethods, ...cashMethods];
  }

  static List<PaymentMethodOption> listFromArgs(RouteArgsReader reader) {
    final raw = reader.list([
      'payment_methods',
      'paymentMethods',
      'payments',
      'payment_options',
      'payment.options',
      'ride.payment_methods',
    ]);
    if (raw == null || raw.isEmpty) {
      return PaymentMethodOption.normalizeList(_fallbackMethods);
    }

    final items = <PaymentMethodOption>[];
    for (final entry in raw) {
      if (entry is! Map) continue;
      final nested = RouteArgsReader(entry);
      final id =
          nested.string(['id', 'code', 'slug']) ?? 'method-${items.length}';
      final title = nested.string(['title', 'label', 'name', 'display']) ??
          'Payment method';
      final subtitle = nested.string(['subtitle', 'description', 'note']);
      final type = nested.string(['type', 'method', 'category']);
      final isDefault = nested.boolean(['default', 'is_default']) ?? false;
      items.add(
        PaymentMethodOption(
          id: id,
          title: title,
          subtitle: subtitle,
          type: PaymentMethodTypeX.fromString(type),
          isDefault: isDefault,
        ),
      );
    }
    if (items.isEmpty) {
      return PaymentMethodOption.normalizeList(_fallbackMethods);
    }
    return PaymentMethodOption.normalizeList(items);
  }

  IconData get icon {
    switch (type) {
      case PaymentMethodType.card:
        return Icons.credit_card_rounded;
      case PaymentMethodType.cash:
        return Icons.payments_rounded;
      case PaymentMethodType.wallet:
        return Icons.account_balance_wallet_rounded;
      case PaymentMethodType.other:
        return Icons.payment_rounded;
    }
  }

  static const List<PaymentMethodOption> _fallbackMethods = [
    _paystackOpenEntry,
  ];
}

enum PaymentMethodType { card, cash, wallet, other }

extension PaymentMethodTypeX on PaymentMethodType {
  static PaymentMethodType fromString(String? value) {
    if (value == null) return PaymentMethodType.other;
    final normalized = value.toLowerCase();
    if (normalized.contains('card') ||
        normalized.contains('visa') ||
        normalized.contains('master')) {
      return PaymentMethodType.card;
    }
    if (normalized.contains('cash') || normalized.contains('money')) {
      return PaymentMethodType.cash;
    }
    if (normalized.contains('wallet')) return PaymentMethodType.wallet;
    return PaymentMethodType.other;
  }
}

List<String> _extractCompliments(RouteArgsReader reader) {
  // Define the new authoritative default tags
  const defaultTags = [
    'Fast Pickup',
    'Secure Packaging',
    'Courteous Rider',
    'Accurate Tracking',
    'Timely Delivery'
  ];

  final raw = reader.list(['compliments', 'tags', 'feedback_tags', 'ride.compliments']);
  
  // If no tags are provided by backend, use the new defaults
  if (raw == null || raw.isEmpty) {
    return defaultTags;
  }

  final tags = <String>[];
  for (final item in raw) {
    if (item is String && item.trim().isNotEmpty) {
      final tag = item.trim();
      // Only add if it's not one of the old generic tags (optional cleanup)
      if (!['Great driver', 'Clean car', 'Safe driving', 'Friendly', 'Fast Delivery', 'Careful Handling', 'Polite Rider', 'Good Communication', 'On-time Arrival'].contains(tag)) {
        tags.add(tag);
      }
    } else if (item is Map) {
      final text = RouteArgsReader(item).string(['label', 'name', 'title']);
      if (text != null) tags.add(text);
    }
  }

  // If the filtered list is empty or matches old defaults, return the new authoritative defaults
  return tags.isEmpty ? defaultTags : tags;
}

String _formatCurrency(double amount, String symbol) {
  final formatter = NumberFormat.currency(symbol: symbol, decimalDigits: 0);
  return formatter.format(amount);
}

class _PromoInput extends StatelessWidget {
  const _PromoInput({
    required this.controller,
    required this.isApplying,
    this.message,
    required this.onApply,
  });

  final TextEditingController controller;
  final bool isApplying;
  final String? message;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _surfaceDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Promo Code',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppTheme.text,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  decoration: InputDecoration(
                    hintText: 'Enter code',
                    hintStyle: const TextStyle(fontSize: 13, color: AppTheme.muted),
                    fillColor: AppTheme.bg,
                    filled: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                height: 48,
                child: ElevatedButton(
                  onPressed: isApplying ? null : onApply,
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: isApplying
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation(Colors.white),
                          ),
                        )
                      : const Text('Apply'),
                ),
              ),
            ],
          ),
          if (message != null) ...[
            const SizedBox(height: 8),
            Text(
              message!,
              style: TextStyle(
                fontSize: 12,
                color: message!.toLowerCase().contains('applied')
                    ? AppTheme.success
                    : AppTheme.error,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MarketplaceCrossSellCard extends StatelessWidget {
  final VoidCallback onBrowse;

  const _MarketplaceCrossSellCard({required this.onBrowse});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.primarySoft,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.primary,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.restaurant_rounded,
              color: Colors.white,
              size: 22,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text(
                  'Feeling hungry?',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: AppTheme.primaryDark,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'Order food delivered to your destination',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          ElevatedButton(
            onPressed: onBrowse,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primary,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              minimumSize: const Size(60, 32),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: const Text('Browse', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

