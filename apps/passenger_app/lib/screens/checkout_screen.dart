// Marketplace behaviour must stay in parity with the WhatsApp bot / passenger app — update docs/superpowers/checklists/marketplace-app-bot-parity.md and the parity fixtures when changing it.

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:core/api_client.dart';
import 'package:core/models/merchant.dart';
import 'package:core/models/order_quote.dart';
import 'package:core/models/cart_selection.dart';
import 'package:core/theme.dart';
import 'package:core/auth_store.dart';
import 'package:core/utils/error_message.dart';
import 'package:core/utils/money.dart';

import '../api_config.dart';
import '../providers/cart_notifier.dart';
import '../providers/order_state_notifier.dart';
import '../widgets/item_details_sheet.dart';

enum DeliveryType { instant, shared }

class CheckoutScreen extends StatefulWidget {
  final ApiClient? apiClient;
  const CheckoutScreen({super.key, this.apiClient});

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen>
    with WidgetsBindingObserver {
  Merchant? _merchant;
  bool _placingOrder = false;
  String? _error;

  bool _checkoutLaunched = false;
  int? _pendingOrderId;
  String? _pendingPaymentReference;
  bool _verifyingPayment = false;
  bool _paymentConfirmed = false;
  String? _verificationError;
  bool _dialogShowing = false;
  StateSetter? _dialogSetState;

  String? _deliveryAddress;
  double? _deliveryLat;
  double? _deliveryLng;

  DeliveryType _deliveryType = DeliveryType.instant;
  String _selectedPaymentMethod = 'paystack';
  final TextEditingController _notesCtrl = TextEditingController();

  late final String _idempotencyKey = _generateIdempotencyKey();
  static String _generateIdempotencyKey() {
    final random = Random.secure();
    final values = List<int>.generate(16, (i) => random.nextInt(256));
    return values.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  OrderQuote? _currentQuote;
  bool _refreshingQuote = false;
  String? _quoteError;
  int _quoteSequence = 0;
  Timer? _debounceTimer;

  Uint8List? _prescriptionBytes;

  ApiClient _apiClient(String? token) =>
      widget.apiClient ?? ApiClient(baseUrl: apiBase, authToken: token);

  bool _requiresPrescription(CartNotifier cart) {
    if (_currentQuote != null) {
      return _currentQuote!.requiresPrescription;
    }
    return cart.requiresPrescription;
  }

  Future<void> _pickPrescription(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 1600,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (bytes.lengthInBytes > 5 * 1024 * 1024) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Prescription image must be 5 MB or smaller.'),
              backgroundColor: AppTheme.error,
            ),
          );
        }
        return;
      }
      if (mounted) {
        setState(() {
          _prescriptionBytes = bytes;
        });
      }
    } catch (e) {
      debugPrint('Error picking prescription: $e');
    }
  }

  void _showPrescriptionSourceSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Upload Doctor\'s Prescription',
                style: GoogleFonts.inter(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Take a clear photo or select from your gallery',
                style: TextStyle(color: AppTheme.muted, fontSize: 13),
              ),
              const SizedBox(height: 20),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: AppTheme.primarySoft,
                  child: Icon(Icons.camera_alt_rounded, color: AppTheme.primary),
                ),
                title: const Text('Take Photo',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickPrescription(ImageSource.camera);
                },
              ),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: AppTheme.primarySoft,
                  child: Icon(Icons.photo_library_rounded, color: AppTheme.primary),
                ),
                title: const Text('Choose from Gallery',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                onTap: () {
                  Navigator.pop(ctx);
                  _pickPrescription(ImageSource.gallery);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadInitialAddress();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        final cart = context.read<CartNotifier>();
        cart.addListener(_onCartChanged);
      } catch (_) {}
      _refreshQuote();
    });
  }

  void _onCartChanged() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 400), () {
      if (mounted) _refreshQuote();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_checkoutLaunched &&
          _pendingOrderId != null &&
          !_verifyingPayment &&
          !_paymentConfirmed) {
        _confirmOrderPayment(_pendingOrderId!);
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final cart = context.read<CartNotifier>();
    if (_merchant == null) {
      final args = ModalRoute.of(context)?.settings.arguments;
      if (args is Merchant && cart.merchantIds.contains(args.id)) {
        _merchant = args;
      } else if (cart.merchantIds.isNotEmpty) {
        _loadCartMerchant(cart.merchantIds.first);
      }
    }
  }

  Future<void> _loadCartMerchant(int merchantId) async {
    try {
      final token = context.read<AuthStore>().token;
      final api = _apiClient(token);
      final res = await api.get('/merchants/$merchantId');
      if (res is Map && mounted) {
        final mData = res['merchant'] ?? res;
        if (mData is Map) {
          setState(() {
            _merchant = Merchant.fromJson(Map<String, dynamic>.from(mData));
          });
        }
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounceTimer?.cancel();
    try {
      context.read<CartNotifier>().removeListener(_onCartChanged);
    } catch (_) {}
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadInitialAddress() async {
    final prefs = await SharedPreferences.getInstance();
    final savedAddr = prefs.getString('last_delivery_address');
    final savedLat = prefs.getDouble('last_delivery_lat');
    final savedLng = prefs.getDouble('last_delivery_lng');

    if (savedAddr != null && savedLat != null && savedLng != null) {
      if (mounted) {
        setState(() {
          _deliveryAddress = savedAddr;
          _deliveryLat = savedLat;
          _deliveryLng = savedLng;
        });
        _refreshQuote();
      }
      return;
    }

    try {
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.whileInUse ||
          permission == LocationPermission.always) {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 4),
          ),
        );
        if (mounted) {
          setState(() {
            _deliveryLat = pos.latitude;
            _deliveryLng = pos.longitude;
            _deliveryAddress = 'Current Location';
          });
          _refreshQuote();
        }
        return;
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _deliveryAddress = null;
        _deliveryLat = null;
        _deliveryLng = null;
      });
      _refreshQuote();
    }
  }

  Future<void> _refreshQuote() async {
    final cart = context.read<CartNotifier>();
    if (cart.isEmpty) return;

    final seq = ++_quoteSequence;
    setState(() {
      _refreshingQuote = true;
      _quoteError = null;
    });

    try {
      String? token;
      try {
        token = context.read<AuthStore?>()?.token;
      } catch (_) {}
      final api = _apiClient(token);

      final quotePayload = {
        'items': cart.items.values.map((ci) => {
          'menu_item_id': ci.menuItem.id,
          'quantity': ci.quantity,
          'options': ci.optionIds,
          if (ci.note != null && ci.note!.trim().isNotEmpty)
            'notes': ci.note!.trim(),
        }).toList(),
        if (_deliveryAddress != null) 'delivery_address': _deliveryAddress,
        if (_deliveryLat != null) 'delivery_lat': _deliveryLat,
        if (_deliveryLng != null) 'delivery_lng': _deliveryLng,
        'delivery_type': _deliveryType.name,
      };

      final res = await api.post('/merchant-orders/quote', quotePayload);
      if (seq != _quoteSequence || !mounted) return;

      if (res is Map) {
        setState(() {
          _currentQuote = OrderQuote.fromJson(Map<String, dynamic>.from(res));
          _refreshingQuote = false;
          _quoteError = null;
        });
      }
    } catch (e) {
      debugPrint('Quote refresh error: $e');
      if (seq != _quoteSequence || !mounted) return;
      setState(() {
        _refreshingQuote = false;
        _quoteError = "Couldn't refresh prices — tap to retry";
      });
    } finally {
      if (seq == _quoteSequence && mounted) {
        setState(() => _refreshingQuote = false);
      }
    }
  }

  Future<void> _changeAddress() async {
    final cart = context.read<CartNotifier>();
    final isCartMerchant =
        _merchant != null && cart.merchantIds.contains(_merchant!.id);
    final result = await Navigator.pushNamed(
      context,
      '/delivery-address',
      arguments: {
        'merchant_lat': isCartMerchant ? _merchant!.lat : _deliveryLat,
        'merchant_lng': isCartMerchant ? _merchant!.lng : _deliveryLng,
        'merchant_address': isCartMerchant ? _merchant!.address : '',
        'select_only': true,
        'current_address': _deliveryAddress,
      },
    );

    if (result is Map && mounted) {
      final addr = result['delivery_address']?.toString() ??
          result['address']?.toString() ??
          result['placeName']?.toString();
      final lat = (result['delivery_lat'] ?? result['lat']) as num?;
      final lng = (result['delivery_lng'] ?? result['lng']) as num?;

      if (addr != null && lat != null && lng != null) {
        setState(() {
          _deliveryAddress = addr;
          _deliveryLat = lat.toDouble();
          _deliveryLng = lng.toDouble();
        });

        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('last_delivery_address', _deliveryAddress!);
        await prefs.setDouble('last_delivery_lat', _deliveryLat!);
        await prefs.setDouble('last_delivery_lng', _deliveryLng!);

        _refreshQuote();
      }
    }
  }

  Future<void> _placeOrder() async {
    final cart = context.read<CartNotifier>();
    if (cart.isEmpty) return;

    if (_deliveryAddress == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please add a delivery address to complete your order.'),
          backgroundColor: AppTheme.error,
        ),
      );
      _changeAddress();
      return;
    }

    if (_currentQuote != null && !_currentQuote!.canPlaceOrder) {
      final firstErr = _currentQuote!.lines
          .expand((l) => l.errors)
          .firstOrNull ?? 'Please resolve the item issues before ordering.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(firstErr),
          backgroundColor: AppTheme.error,
        ),
      );
      return;
    }

    if (_requiresPrescription(cart) && _prescriptionBytes == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Pharmacy regulation: Please attach your doctor prescription photo to complete this order.'),
          backgroundColor: AppTheme.error,
        ),
      );
      return;
    }

    setState(() {
      _placingOrder = true;
      _error = null;
    });

    try {
      String? token;
      try {
        token = context.read<AuthStore?>()?.token;
      } catch (_) {}
      final api = _apiClient(token);

      final isCartMerchant =
          _merchant != null && cart.merchantIds.contains(_merchant!.id);
      final orderPayload = {
        if (isCartMerchant) 'merchant_id': _merchant!.id,
        'merchant_ids': cart.merchantIds.toList(),
        'items': cart.items.values
            .map((ci) => {
                  'menu_item_id': ci.menuItem.id,
                  'quantity': ci.quantity,
                  'options': ci.optionIds,
                  if (ci.note != null && ci.note!.trim().isNotEmpty)
                    'notes': ci.note!.trim(),
                })
            .toList(),
        'delivery_address': _deliveryAddress,
        'delivery_lat': _deliveryLat,
        'delivery_lng': _deliveryLng,
        'delivery_type': _deliveryType.name,
        'payment_method_id': _selectedPaymentMethod,
        if (_notesCtrl.text.trim().isNotEmpty)
          'special_instructions': _notesCtrl.text.trim(),
        'idempotency_key': _idempotencyKey,
        'source': 'app',
        if (_prescriptionBytes != null)
          'prescription_photo_base64':
              'data:image/jpeg;base64,${base64Encode(_prescriptionBytes!)}',
      };

      final response = await api.post('/merchant-orders', orderPayload);
      final orderData = response['order'] ?? response;
      final orderId = orderData['id'] is int
          ? orderData['id']
          : int.tryParse(orderData['id']?.toString() ?? '');
      final authUrl = response['authorization_url']?.toString();
      final paymentRef = response['payment_reference']?.toString() ??
          orderData['payment_reference']?.toString();
      final groupReference = response['group_reference']?.toString();
      final requiresAcceptance = response['requires_acceptance'] == true;

      final List<int> orderIds = [];
      if (response['orders'] is List) {
        for (final item in response['orders']) {
          if (item is Map) {
            final id = item['id'] is int
                ? item['id'] as int
                : int.tryParse(item['id']?.toString() ?? '');
            if (id != null) orderIds.add(id);
          }
        }
      }
      if (orderIds.isEmpty && orderId != null) {
        orderIds.add(orderId);
      }

      cart.clearCart();
      if (mounted) {
        context.read<OrderStateNotifier?>()?.refresh();
      }

      _pendingOrderId = orderId;
      _pendingPaymentReference = paymentRef;

      if (!requiresAcceptance && authUrl != null && authUrl.isNotEmpty) {
        await _launchPaymentUrl(authUrl);
      }

      if (!mounted) return;
      await _showOrderSuccessDialog(orderId,
          authUrl: authUrl,
          orderIds: orderIds,
          groupReference: groupReference,
          requiresAcceptance: requiresAcceptance);
    } catch (e) {
      debugPrint('Order placement error: $e');
      if (!mounted) return;

      final errStr = e.toString().toLowerCase();
      if (errStr.contains('409') || errStr.contains('already being placed')) {
        setState(() {
          _error = 'Your order is already being placed…';
          _placingOrder = true;
        });
        await Future.delayed(const Duration(seconds: 3));
        if (mounted) {
          try {
            final token = context.read<AuthStore>().token;
            final api = _apiClient(token);
            await api.get('/merchant-orders');
            if (mounted) {
              context.read<OrderStateNotifier?>()?.refresh();
              cart.clearCart();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Your order was received and is processing.')),
              );
              Navigator.pop(context);
              return;
            }
          } catch (_) {}
          setState(() {
            _placingOrder = false;
          });
        }
        return;
      }

      setState(() {
        _error = userFacingError(e);
        _placingOrder = false;
      });
    }
  }

  Future<bool> _launchPaymentUrl(String url) async {
    _checkoutLaunched = true;
    try {
      final uri = Uri.parse(url);
      bool launched = false;
      try {
        launched = await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
      } catch (_) {
        launched = false;
      }
      if (!launched) {
        launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      return launched;
    } catch (e) {
      debugPrint('Failed to launch Paystack URL: $e');
      return false;
    }
  }

  Future<void> _confirmOrderPayment(int orderId) async {
    if (_verifyingPayment || _paymentConfirmed) return;
    setState(() {
      _verifyingPayment = true;
      _verificationError = null;
    });
    _dialogSetState?.call(() {});

    final token = context.read<AuthStore>().token;
    final api = _apiClient(token);
    try {
      final res = await api.post(
        '/merchant-orders/$orderId/confirm-payment',
        {
          if (_pendingPaymentReference != null)
            'reference': _pendingPaymentReference,
        },
      );
      if (!mounted) return;
      final status = res is Map
          ? (res['payment_status']?.toString() ?? res['status']?.toString())
          : null;
      // Only 'paid' means the order is actually going to be fulfilled. The old check
      // (`success == true && payment_status != 'failed'`) also matched
      // 'refunded' — the response confirmPayment sends when the money arrived for
      // an order that had already been cancelled or declined before payment. That response
      // legitimately has success: true (the refund succeeded), so this screen was sending the
      // customer to track an order that was never going to be delivered.
      final isPaid = status == 'paid';
      if (isPaid) {
        setState(() {
          _paymentConfirmed = true;
          _verifyingPayment = false;
        });
        _dialogSetState?.call(() {});
        if (_dialogShowing && Navigator.of(context, rootNavigator: true).canPop()) {
          Navigator.of(context, rootNavigator: true).pop();
        }
        Navigator.of(context).pushReplacementNamed(
          '/order-tracking',
          arguments: orderId,
        );
        return;
      }

      if (status == 'refunded_to_wallet' || status == 'refunded') {
        setState(() {
          _verifyingPayment = false;
          _verificationError = null;
        });
        _dialogSetState?.call(() {});
        if (_dialogShowing && Navigator.of(context, rootNavigator: true).canPop()) {
          Navigator.of(context, rootNavigator: true).pop();
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text((res is Map ? res['message']?.toString() : null) ??
                  'This order was cancelled before payment landed, so your payment is being refunded to the card or account you paid with.'),
              backgroundColor: AppTheme.error,
            ),
          );
          Navigator.of(context).pop();
        }
        return;
      }

      setState(() {
        _verifyingPayment = false;
        _verificationError = 'Payment not confirmed yet';
      });
      _dialogSetState?.call(() {});
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _verifyingPayment = false;
        _verificationError = 'Payment not confirmed yet';
      });
      _dialogSetState?.call(() {});
    }
  }

  Future<void> _retryOrderPayment(int orderId) async {
    final token = context.read<AuthStore>().token;
    final api = _apiClient(token);
    setState(() {
      _verifyingPayment = true;
      _verificationError = null;
    });
    _dialogSetState?.call(() {});
    try {
      final res = await api.post(
        '/merchant-orders/$orderId/retry-payment',
        {'source': 'app'},
      );
      if (!mounted) return;
      final authUrl = res is Map ? res['authorization_url']?.toString() : null;
      final ref = res is Map ? res['payment_reference']?.toString() : null;
      setState(() => _verifyingPayment = false);
      _dialogSetState?.call(() {});
      if (authUrl != null && authUrl.isNotEmpty) {
        _pendingPaymentReference = ref;
        _checkoutLaunched = true;
        await _launchPaymentUrl(authUrl);
      } else {
        setState(() {
          _verificationError = 'Payment not confirmed yet';
        });
        _dialogSetState?.call(() {});
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _verifyingPayment = false;
        _verificationError = 'Payment not confirmed yet';
      });
      _dialogSetState?.call(() {});
    }
  }

  Future<void> _showOrderSuccessDialog(int? orderId,
      {String? authUrl,
      List<int> orderIds = const [],
      String? groupReference,
      bool requiresAcceptance = false}) async {
    HapticFeedback.heavyImpact();
    _dialogShowing = true;
    Timer? approvalPoller;
    bool isApproved = false;
    bool isCancelledOrDeclined = false;
    String? currentAuthUrl = authUrl;
    final targetId =
        groupReference ?? orderId ?? (orderIds.isNotEmpty ? orderIds.first : null);

    try {
      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (dialogCtx) => StatefulBuilder(
          builder: (dialogCtx, setDialogState) {
            _dialogSetState = setDialogState;

            if (requiresAcceptance &&
                !isApproved &&
                !isCancelledOrDeclined &&
                approvalPoller == null &&
                targetId != null) {
              void checkApprovalStatus() async {
                if (!_dialogShowing || !mounted) return;
                try {
                  final token = context.read<AuthStore>().token;
                  final api = _apiClient(token);
                  final res = await api.get('/merchant-orders/$targetId');
                  if (!_dialogShowing || !mounted) return;

                  final data = res is Map ? (res['order'] ?? res) : null;
                  if (data is Map) {
                    final groupList = (res['group_orders'] is List)
                        ? (res['group_orders'] as List).whereType<Map>().toList()
                        : <Map>[];

                    final statusStr = data['status']?.toString();
                    final acceptanceStr = data['acceptance_status']?.toString();
                    final groupAuthUrl = groupList.firstWhere(
                      (g) =>
                          g['authorization_url'] != null &&
                          g['authorization_url'].toString().isNotEmpty,
                      orElse: () => const {},
                    )['authorization_url']?.toString();
                    final polledAuthUrl = res['authorization_url']?.toString() ??
                        data['authorization_url']?.toString() ??
                        groupAuthUrl;
                    if (polledAuthUrl != null && polledAuthUrl.isNotEmpty) {
                      currentAuthUrl = polledAuthUrl;
                    }

                    final anyCancelled = statusStr == 'cancelled' ||
                        statusStr == 'declined' ||
                        acceptanceStr == 'declined' ||
                        acceptanceStr == 'cancelled' ||
                        groupList.any((g) =>
                            g['status'] == 'cancelled' ||
                            g['status'] == 'declined' ||
                            g['acceptance_status'] == 'declined' ||
                            g['acceptance_status'] == 'cancelled');

                    if (anyCancelled) {
                      approvalPoller?.cancel();
                      approvalPoller = null;
                      setDialogState(() {
                        isCancelledOrDeclined = true;
                      });
                      return;
                    }

                    bool allAccepted = false;
                    if (groupList.isNotEmpty) {
                      allAccepted = groupList.every((g) =>
                          g['acceptance_status'] == 'accepted' ||
                          g['acceptance_required'] == false ||
                          g['status'] == 'confirmed' ||
                          g['status'] == 'preparing');
                    } else {
                      allAccepted = acceptanceStr == 'accepted' ||
                          statusStr == 'confirmed' ||
                          statusStr == 'preparing';
                    }

                    if (allAccepted) {
                      approvalPoller?.cancel();
                      approvalPoller = null;
                      HapticFeedback.mediumImpact();
                      setDialogState(() {
                        isApproved = true;
                      });
                    }
                  }
                } catch (e) {
                  debugPrint('Approval polling check error: $e');
                }
              }

              approvalPoller = Timer.periodic(
                const Duration(seconds: 3),
                (_) => checkApprovalStatus(),
              );
              Future.delayed(
                const Duration(milliseconds: 600),
                checkApprovalStatus,
              );
            }

            return Dialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(
                        color: isCancelledOrDeclined
                            ? AppTheme.error.withValues(alpha: 0.12)
                            : AppTheme.primarySoft,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: Icon(
                          isCancelledOrDeclined
                              ? Icons.cancel_rounded
                              : Icons.check_circle_rounded,
                          color: isCancelledOrDeclined
                              ? AppTheme.error
                              : AppTheme.primary,
                          size: 48,
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      isCancelledOrDeclined
                          ? 'Order Cancelled'
                          : (isApproved
                              ? 'Order Approved! 🎉'
                              : 'Order Placed! 🎉'),
                      style: GoogleFonts.inter(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: isCancelledOrDeclined
                            ? AppTheme.error
                            : AppTheme.text,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isCancelledOrDeclined
                          ? 'The merchant was unable to accept your order.'
                          : (isApproved
                              ? (orderIds.length > 1
                                  ? 'All stores have approved your order! Please complete payment to start fulfillment.'
                                  : 'The merchant has approved your order! Please complete payment to start fulfillment.')
                              : (requiresAcceptance
                                  ? (orderIds.length > 1
                                      ? 'Your order from ${orderIds.length} stores has been placed. The merchants will review and accept it — you\'ll be asked to pay once they confirm.'
                                      : (orderId != null
                                          ? 'Order #$orderId has been placed. The merchant will review it and you\'ll be notified to pay once they accept.'
                                          : 'Your order has been placed. You\'ll be asked to pay once the merchant accepts it.'))
                                  : (orderIds.length > 1
                                      ? 'Your order from ${orderIds.length} stores has been received. Please ensure your online payment is completed so the vendors can confirm and process your items.'
                                      : (orderId != null
                                          ? 'Order #$orderId has been received. Please ensure your online payment is completed so the vendor can confirm and process your items.'
                                          : 'Your order has been placed. Please complete online payment so the vendor can confirm and process your items.')))),
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        color: AppTheme.muted,
                        height: 1.4,
                      ),
                    ),
                    if (isCancelledOrDeclined) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: AppTheme.error.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          'Declined / Cancelled',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.error,
                          ),
                        ),
                      ),
                    ] else if (isApproved) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: AppTheme.success.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.check_circle_rounded, color: AppTheme.success, size: 18),
                            const SizedBox(width: 8),
                            Text(
                              'Merchant Approved',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.success,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else if (requiresAcceptance) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        decoration: BoxDecoration(
                          color: AppTheme.primarySoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              'Waiting for merchant approval…',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (_verifyingPayment) ...[
                      const SizedBox(height: 16),
                      const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          ),
                          SizedBox(width: 10),
                          Text(
                            'Confirming payment…',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ] else if (_verificationError != null) ...[
                      const SizedBox(height: 16),
                      Text(
                        _verificationError!,
                        style: const TextStyle(
                            color: AppTheme.error,
                            fontWeight: FontWeight.w600,
                            fontSize: 13),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          if (orderId != null)
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => _confirmOrderPayment(orderId),
                                child: const Text('Check again'),
                              ),
                            ),
                          if (orderId != null) const SizedBox(width: 8),
                          if (orderId != null)
                            Expanded(
                              child: ElevatedButton(
                                onPressed: () => _retryOrderPayment(orderId),
                                child: const Text('Pay again'),
                              ),
                            ),
                        ],
                      ),
                    ] else if (!isCancelledOrDeclined &&
                        (!requiresAcceptance || isApproved) &&
                        currentAuthUrl != null &&
                        currentAuthUrl!.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: () => _launchPaymentUrl(currentAuthUrl!),
                          icon: const Icon(Icons.payment_rounded, size: 18),
                          label: const Text('Complete Payment (Paystack)',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppTheme.rMd),
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    if (isCancelledOrDeclined) ...[
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: () {
                            Navigator.pop(dialogCtx);
                            Navigator.pushReplacementNamed(context, '/merchants');
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppTheme.rMd),
                            ),
                          ),
                          child: const Text('Back to Marketplace',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ] else ...[
                      SizedBox(
                        width: double.infinity,
                        child: (currentAuthUrl != null &&
                                currentAuthUrl!.isNotEmpty &&
                                (!requiresAcceptance || isApproved))
                            ? OutlinedButton(
                                onPressed: () {
                                  Navigator.pop(dialogCtx);
                                  Navigator.pushReplacementNamed(
                                    context,
                                    '/order-tracking',
                                    arguments: targetId,
                                  );
                                },
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppTheme.primary,
                                  side: const BorderSide(color: AppTheme.primary),
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(AppTheme.rMd),
                                  ),
                                ),
                                child: const Text(
                                  'Track Order Live 📍',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                              )
                            : ElevatedButton(
                                onPressed: () {
                                  Navigator.pop(dialogCtx);
                                  if (targetId != null) {
                                    Navigator.pushReplacementNamed(
                                      context,
                                      '/order-tracking',
                                      arguments: targetId,
                                    );
                                  } else {
                                    Navigator.pop(context);
                                  }
                                },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.primary,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(AppTheme.rMd),
                                  ),
                                ),
                                child: const Text(
                                  'Track Order Live 📍',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () {
                          Navigator.pop(dialogCtx);
                          Navigator.pushReplacementNamed(context, '/merchants');
                        },
                        child: const Text('Back to Marketplace'),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      );
    } finally {
      approvalPoller?.cancel();
      approvalPoller = null;
      _dialogShowing = false;
      _dialogSetState = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<CartNotifier>();

    if (cart.isEmpty) {
      return Scaffold(
        backgroundColor: AppTheme.bg,
        appBar: AppBar(
          title: const Text('Checkout'),
          backgroundColor: Colors.white,
          foregroundColor: AppTheme.text,
          elevation: 0,
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.shopping_bag_outlined,
                  size: 64,
                  color: AppTheme.muted,
                ),
                const SizedBox(height: 16),
                Text(
                  'Your cart is empty',
                  style: GoogleFonts.inter(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.text,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Add items from a vendor to proceed to checkout.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    color: AppTheme.muted,
                  ),
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.rMd),
                    ),
                  ),
                  child: const Text('Browse Vendors'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final subtotal = _currentQuote?.subtotal ?? cart.total;
    final deliveryFee = _currentQuote?.delivery.deliveryFee ?? 0.0;
    final total = _currentQuote?.total ?? (subtotal + deliveryFee);

    return Scaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(
        title: Text(
          'Checkout',
          style: GoogleFonts.inter(fontWeight: FontWeight.w800),
        ),
        backgroundColor: Colors.white,
        foregroundColor: AppTheme.text,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
          onPressed: () => Navigator.pop(context),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(48),
          child: Container(
            color: Theme.of(context).colorScheme.surface,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: const _CheckoutStepBar(currentStep: 1),
          ),
        ),
      ),
      body: Stack(
        children: [
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (cart.isMultiVendor) ...[
                      _buildMultiMerchantCard(cart),
                      const SizedBox(height: 16),
                    ] else if (_merchant != null &&
                        cart.merchantIds.contains(_merchant!.id)) ...[
                      _buildMerchantCard(_merchant!),
                      const SizedBox(height: 16),
                    ] else if (cart.merchantName.isNotEmpty) ...[
                      _buildSingleMerchantNameCard(cart.merchantName, cart),
                      const SizedBox(height: 16),
                    ],
                    _buildOrderItemsCard(cart),
                    if (_requiresPrescription(cart)) ...[
                      const SizedBox(height: 16),
                      _buildPrescriptionUploadCard(cart),
                    ],
                    const SizedBox(height: 16),
                    _buildDeliveryAddressCard(),
                    const SizedBox(height: 16),
                    _buildDeliveryTypeCard(),
                    const SizedBox(height: 16),
                    _buildPaymentMethodCard(),
                    const SizedBox(height: 16),
                    _buildNotesCard(),
                    const SizedBox(height: 16),
                    _buildPriceSummaryCard(subtotal, total),
                    if (_error != null) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppTheme.error.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(AppTheme.rMd),
                          border: Border.all(color: AppTheme.error.withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.error_outline_rounded,
                                color: AppTheme.error, size: 20),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _error!,
                                style: GoogleFonts.inter(
                                  color: AppTheme.error,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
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
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _buildBottomCTA(total),
          ),
        ],
      ),
    );
  }

  Widget _buildMultiMerchantCard(CartNotifier cart) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        border: Border.all(color: AppTheme.borderLight),
        boxShadow: AppTheme.shadowSm,
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.primarySoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.store_mall_directory_rounded,
              color: AppTheme.primary,
              size: 24,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Multi-Store Order (${cart.vendorCount} Vendors)',
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  cart.merchants.values.join(' • '),
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: AppTheme.muted,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: AppTheme.primarySoft,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'Separate deliveries',
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppTheme.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSingleMerchantNameCard(String name, [CartNotifier? cart]) {
    final prepLabel = (cart != null && !cart.requiresPrep)
        ? 'Store • Ready for pickup (No prep)'
        : (cart != null && cart.maxPrepMinutes > 0)
            ? 'Store • ~${cart.maxPrepMinutes} mins prep'
            : 'Store • Ready for pickup';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        border: Border.all(color: AppTheme.borderLight),
        boxShadow: AppTheme.shadowSm,
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.primarySoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.storefront_rounded,
              color: AppTheme.primary,
              size: 24,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  prepLabel,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: AppTheme.muted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: AppTheme.primarySoft,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'Accepts orders',
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppTheme.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMerchantCard(Merchant m) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        border: Border.all(color: AppTheme.borderLight),
        boxShadow: AppTheme.shadowSm,
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.primarySoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.storefront_rounded,
              color: AppTheme.primary,
              size: 24,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  m.businessName,
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${m.categoryName} • ${m.estimatedMinutes == 0 || !m.requiresPrep ? 'Ready for pickup (No prep)' : '${m.estimatedMinutes ?? 25} mins prep'}',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: AppTheme.muted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: AppTheme.primarySoft,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              'Accepts orders',
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppTheme.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrderItemsCard(CartNotifier cart) {
    // Group lines by merchantId
    final Map<int, List<CartItem>> itemsByMerchant = {};
    for (final ci in cart.items.values) {
      itemsByMerchant.putIfAbsent(ci.menuItem.merchantId, () => []).add(ci);
    }

    final totalCount = cart.itemCount;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        border: Border.all(color: AppTheme.borderLight),
        boxShadow: AppTheme.shadowSm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Your Order ($totalCount items)',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  color: AppTheme.text,
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(50, 24),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  'Add more',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: AppTheme.primary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...itemsByMerchant.entries.map((entry) {
            final mId = entry.key;
            final mItems = entry.value;
            final mName = cart.merchants[mId] ?? (mItems.isNotEmpty ? mItems.first.merchantName : 'Store');
            final idx = itemsByMerchant.keys.toList().indexOf(mId);

            // Check if vendor has status in quote
            final vendorQuote = _currentQuote?.vendors.cast<QuoteVendor?>().firstWhere(
              (v) => v != null && v.merchantId == mId,
              orElse: () => null,
            );
            final double vendorSubtotal = vendorQuote?.subtotal ??
                mItems.fold<double>(0.0, (double sum, i) => sum + i.lineTotal);
            final isClosed = vendorQuote != null && !vendorQuote.isOpen;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (idx > 0) ...[
                  const SizedBox(height: 12),
                  const Divider(height: 1),
                  const SizedBox(height: 12),
                ] else ...[
                  const Divider(height: 1),
                  const SizedBox(height: 8),
                ],
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.storefront_rounded,
                            size: 16, color: AppTheme.primary),
                        const SizedBox(width: 6),
                        Text(
                          mName,
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: AppTheme.text,
                          ),
                        ),
                      ],
                    ),
                    if (itemsByMerchant.length > 1)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceSubtle,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Delivery ${idx + 1} of ${itemsByMerchant.length}',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.muted,
                          ),
                        ),
                      ),
                  ],
                ),
                if (isClosed) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.error.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppTheme.error.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.warning_amber_rounded, size: 18, color: AppTheme.error),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '$mName is currently closed.',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.error,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            for (final item in mItems) {
                              cart.decrementLine(item.lineKey);
                            }
                            _refreshQuote();
                          },
                          child: const Text('Remove items', style: TextStyle(color: AppTheme.error, fontWeight: FontWeight.bold, fontSize: 12)),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                ...mItems.map((ci) {
                  final globalIdx = cart.items.values.toList().indexOf(ci);
                  return _buildOrderItemRow(ci, cart, globalIdx);
                }),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Vendor Subtotal',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: AppTheme.muted,
                      ),
                    ),
                    Text(
                      formatNaira(vendorSubtotal),
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: _refreshingQuote ? AppTheme.muted : AppTheme.text,
                      ),
                    ),
                  ],
                ),
              ],
            );
          }),
        ],
      ),
    );
  }

  Widget _buildOrderItemRow(CartItem ci, CartNotifier cart, int index) {
    QuoteLine? qLine;
    if (_currentQuote != null && index >= 0 && index < _currentQuote!.lines.length) {
      final candidate = _currentQuote!.lines[index];
      if (candidate.menuItemId == ci.menuItem.id) {
        qLine = candidate;
      }
    }
    qLine ??= _currentQuote?.lines.cast<QuoteLine?>().firstWhere(
      (l) {
        if (l == null || l.menuItemId != ci.menuItem.id) return false;
        final lineOptionIds = l.selectedOptions.map((o) => o.optionId).toSet();
        final cartOptionIds = ci.optionIds.toSet();
        return lineOptionIds.length == cartOptionIds.length &&
            lineOptionIds.containsAll(cartOptionIds);
      },
      orElse: () => null,
    );

    final lineTotal = qLine?.lineTotal ?? ci.lineTotal;
    final lineErrors = qLine?.errors ?? const <String>[];
    final lineWarnings = qLine?.warnings ?? const <String>[];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Stepper with 44x44 touch targets
              Container(
                decoration: BoxDecoration(
                  color: AppTheme.primarySoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        cart.decrementLine(ci.lineKey);
                        _refreshQuote();
                      },
                      child: const SizedBox(
                        width: 44,
                        height: 44,
                        child: Center(
                          child: Icon(Icons.remove, size: 16, color: AppTheme.primary),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        '${ci.quantity}',
                        style: GoogleFonts.inter(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          color: AppTheme.primary,
                        ),
                      ),
                    ),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        cart.addSelection(
                          CartSelection(
                            item: ci.menuItem,
                            optionIds: ci.optionIds,
                            selectedOptions: ci.selectedOptions,
                            note: ci.note,
                            quantity: 1,
                            unitPrice: ci.unitPrice,
                          ),
                          ci.merchantName,
                        );
                        _refreshQuote();
                      },
                      child: const SizedBox(
                        width: 44,
                        height: 44,
                        child: Center(
                          child: Icon(Icons.add, size: 16, color: AppTheme.primary),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: InkWell(
                  onTap: () => _editCartLine(ci),
                  borderRadius: BorderRadius.circular(8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              ci.menuItem.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                                color: AppTheme.text,
                              ),
                            ),
                          ),
                          if (!ci.menuItem.requiresPrep)
                            Container(
                              margin: const EdgeInsets.only(left: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppTheme.success.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                'Instant',
                                style: GoogleFonts.inter(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.success,
                                ),
                              ),
                            ),
                          if (ci.menuItem.requiresPrescription)
                            Container(
                              margin: const EdgeInsets.only(left: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppTheme.errorLight,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                'Rx Required',
                                style: GoogleFonts.inter(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.error,
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (ci.optionsSummary.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          ci.optionsSummary,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: AppTheme.muted,
                          ),
                        ),
                      ],
                      if (ci.note != null && ci.note!.trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.warning.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'Note: ${ci.note!.trim()}',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.warning,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatNaira(lineTotal),
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                  color: _refreshingQuote ? AppTheme.muted : AppTheme.text,
                ),
              ),
            ],
          ),
          if (lineErrors.isNotEmpty) ...[
            const SizedBox(height: 6),
            ...lineErrors.map((err) => Container(
              margin: const EdgeInsets.only(top: 4),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppTheme.error.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: AppTheme.error.withValues(alpha: 0.2)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error_outline_rounded, size: 14, color: AppTheme.error),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      err,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.error,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _editCartLine(ci),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 24),
                    ),
                    child: const Text('Change options', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.primary)),
                  ),
                  TextButton(
                    onPressed: () {
                      cart.decrementLine(ci.lineKey);
                      _refreshQuote();
                    },
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 24),
                    ),
                    child: const Text('Remove', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.error)),
                  ),
                ],
              ),
            )),
          ],
          if (lineWarnings.isNotEmpty) ...[
            const SizedBox(height: 4),
            ...lineWarnings.map((w) => Container(
              margin: const EdgeInsets.only(top: 2),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: AppTheme.warning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                w,
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.warning,
                ),
              ),
            )),
          ],
        ],
      ),
    );
  }

  Future<void> _editCartLine(CartItem ci) async {
    final cart = context.read<CartNotifier>();
    final updated = await showModalBottomSheet<CartSelection>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ItemDetailsSheet(
        item: ci.menuItem,
        merchantName: ci.merchantName,
        initialSelection: CartSelection(
          item: ci.menuItem,
          optionIds: ci.optionIds,
          selectedOptions: ci.selectedOptions,
          quantity: ci.quantity,
          note: ci.note,
          unitPrice: ci.unitPrice,
        ),
      ),
    );
    if (updated != null && mounted) {
      cart.updateLine(ci.lineKey, updated);
      _refreshQuote();
    }
  }

  Widget _buildPrescriptionUploadCard(CartNotifier cart) {
    final rxItems = cart.items.values
        .where((ci) => ci.menuItem.requiresPrescription)
        .toList();

    final hasPhoto = _prescriptionBytes != null;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        border: Border.all(
          color: hasPhoto ? AppTheme.success : AppTheme.warning,
          width: 1.5,
        ),
        boxShadow: AppTheme.shadowSm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.medical_services_rounded,
                color: hasPhoto ? AppTheme.success : AppTheme.warning,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Doctor\'s Prescription Required',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: AppTheme.text,
                  ),
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: hasPhoto
                      ? AppTheme.successLight
                      : AppTheme.warningLight,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  hasPhoto ? 'ATTACHED' : 'REQUIRED',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
                    color: hasPhoto ? AppTheme.success : AppTheme.warning,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'The following medication(s) require a valid prescription under pharmacy regulations:',
            style: GoogleFonts.inter(
              fontSize: 13,
              color: AppTheme.muted,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 8),
          ...rxItems.map(
            (ci) => Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 4),
              child: Row(
                children: [
                  const Icon(Icons.circle, size: 6, color: AppTheme.error),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      ci.menuItem.name,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.text,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (hasPhoto) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Stack(
                alignment: Alignment.topRight,
                children: [
                  Image.memory(
                    _prescriptionBytes!,
                    height: 140,
                    width: double.infinity,
                    fit: BoxFit.cover,
                  ),
                  Container(
                    margin: const EdgeInsets.all(8),
                    child: CircleAvatar(
                      radius: 16,
                      backgroundColor: Colors.black54,
                      child: IconButton(
                        padding: EdgeInsets.zero,
                        icon: const Icon(Icons.close,
                            size: 16, color: Colors.white),
                        onPressed: () {
                          setState(() {
                            _prescriptionBytes = null;
                          });
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(Icons.check_circle_rounded,
                    color: AppTheme.success, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Prescription attached for pharmacist review.',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.success,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _showPrescriptionSourceSheet,
                  child: const Text('Change'),
                ),
              ],
            ),
          ] else ...[
            InkWell(
              onTap: _showPrescriptionSourceSheet,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                    vertical: 18, horizontal: 16),
                decoration: BoxDecoration(
                  color: AppTheme.warningLight.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppTheme.warning.withValues(alpha: 0.5),
                  ),
                ),
                child: Column(
                  children: [
                    const Icon(
                      Icons.add_a_photo_rounded,
                      color: AppTheme.warning,
                      size: 32,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Tap to attach Doctor\'s Prescription Photo',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF92400E),
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Camera or Gallery • Max 5MB',
                      style:
                          TextStyle(fontSize: 12, color: AppTheme.muted),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDeliveryAddressCard() {
    final hasAddress = _deliveryAddress != null && _deliveryAddress!.isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        border: Border.all(
          color: hasAddress ? AppTheme.borderLight : AppTheme.error.withValues(alpha: 0.5),
        ),
        boxShadow: AppTheme.shadowSm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.location_on_rounded,
                    color: hasAddress ? AppTheme.primary : AppTheme.error,
                    size: 20,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Delivery Address',
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: AppTheme.text,
                    ),
                  ),
                ],
              ),
              if (hasAddress)
                OutlinedButton(
                  onPressed: _changeAddress,
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppTheme.primary),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    minimumSize: const Size(60, 28),
                  ),
                  child: Text(
                    'Change',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.primary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (hasAddress)
            Text(
              _deliveryAddress!,
              style: GoogleFonts.inter(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.text,
              ),
            )
          else ...[
            Text(
              'Please add a delivery address to calculate accurate delivery fees and place your order.',
              style: GoogleFonts.inter(
                fontSize: 13,
                color: AppTheme.muted,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _changeAddress,
                icon: const Icon(Icons.add_location_alt_outlined, size: 16),
                label: const Text('Add Delivery Address'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.primary,
                  side: const BorderSide(color: AppTheme.primary),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.rMd),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDeliveryTypeCard() {
    final instantFee = _currentQuote?.delivery.instantFee;
    final sharedFee = _currentQuote?.delivery.sharedFee;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        border: Border.all(color: AppTheme.borderLight),
        boxShadow: AppTheme.shadowSm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Delivery Speed',
            style: GoogleFonts.inter(
              fontWeight: FontWeight.w800,
              fontSize: 15,
              color: AppTheme.text,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _deliveryOptionTile(
                  type: DeliveryType.instant,
                  title: 'Instant',
                  eta: '~25-35 min',
                  badge: instantFee != null ? formatNaira(instantFee) : 'Dedicated rider',
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _deliveryOptionTile(
                  type: DeliveryType.shared,
                  title: 'Eco Shared',
                  eta: '~45-60 min',
                  badge: sharedFee != null ? formatNaira(sharedFee) : 'Lower fare',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _deliveryOptionTile({
    required DeliveryType type,
    required String title,
    required String eta,
    required String badge,
  }) {
    final isSelected = _deliveryType == type;

    return GestureDetector(
      onTap: () {
        setState(() => _deliveryType = type);
        _refreshQuote();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.primarySoft : Colors.grey.shade50,
          borderRadius: BorderRadius.circular(AppTheme.rMd),
          border: Border.all(
            color: isSelected ? AppTheme.primary : AppTheme.borderLight,
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  title,
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: isSelected ? AppTheme.primary : AppTheme.text,
                  ),
                ),
                Icon(
                  isSelected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  color: isSelected ? AppTheme.primary : AppTheme.muted,
                  size: 18,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              eta,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppTheme.text,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              badge,
              style: GoogleFonts.inter(
                fontSize: 10,
                color: AppTheme.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPaymentMethodCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        border: Border.all(color: AppTheme.borderLight),
        boxShadow: AppTheme.shadowSm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Payment Method',
            style: GoogleFonts.inter(
              fontWeight: FontWeight.w800,
              fontSize: 15,
              color: AppTheme.text,
            ),
          ),
          const SizedBox(height: 12),
          _paymentRadioTile(
            id: 'paystack',
            label: 'Paystack (Card / Bank Transfer / USSD)',
            icon: Icons.credit_card_rounded,
          ),
          Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.primarySoft.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(AppTheme.rMd),
              border: Border.all(color: AppTheme.primary.withValues(alpha: 0.2)),
            ),
            child: Row(
              children: [
                const Icon(Icons.lock_clock_rounded, size: 20, color: AppTheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Prepayment Required: Marketplace orders must be paid online before vendor preparation and rider dispatch.',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.text,
                      height: 1.3,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _paymentRadioTile({
    required String id,
    required String label,
    required IconData icon,
  }) {
    final isSelected = _selectedPaymentMethod == id;

    return InkWell(
      onTap: () => setState(() => _selectedPaymentMethod = id),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(icon,
                color: isSelected ? AppTheme.primary : AppTheme.muted,
                size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: AppTheme.text,
                ),
              ),
            ),
            Icon(
              isSelected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              color: isSelected ? AppTheme.primary : AppTheme.muted,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNotesCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        border: Border.all(color: AppTheme.borderLight),
        boxShadow: AppTheme.shadowSm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Special Instructions (optional)',
            style: GoogleFonts.inter(
              fontWeight: FontWeight.w700,
              fontSize: 14,
              color: AppTheme.text,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _notesCtrl,
            maxLines: 2,
            style: GoogleFonts.inter(fontSize: 13),
            decoration: InputDecoration(
              hintText: 'e.g. No pepper, ring gate bell on arrival...',
              hintStyle: GoogleFonts.inter(color: AppTheme.muted, fontSize: 13),
              filled: true,
              fillColor: AppTheme.bg,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppTheme.rMd),
                borderSide: BorderSide(color: AppTheme.borderLight),
              ),
              contentPadding: const EdgeInsets.all(12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPriceSummaryCard(double subtotal, double total) {
    final deliveryFee = _currentQuote?.delivery.deliveryFee;
    final feeLabel = deliveryFee != null
        ? formatNaira(deliveryFee)
        : (_refreshingQuote ? 'Calculating...' : '₦0');

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        border: Border.all(color: AppTheme.borderLight),
        boxShadow: AppTheme.shadowSm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Payment Summary',
            style: GoogleFonts.inter(
              fontWeight: FontWeight.w800,
              fontSize: 15,
              color: AppTheme.text,
            ),
          ),
          const SizedBox(height: 12),
          _summaryRow('Subtotal', formatNaira(subtotal)),
          const SizedBox(height: 8),
          _summaryRow(
            'Delivery fee (${_deliveryType == DeliveryType.instant ? 'Instant' : 'Eco Shared'})',
            feeLabel,
          ),
          if (_quoteError != null) ...[
            const SizedBox(height: 6),
            InkWell(
              onTap: _refreshingQuote ? null : _refreshQuote,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppTheme.warning.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.refresh_rounded,
                        size: 14, color: AppTheme.warning),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        _quoteError!,
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: AppTheme.warning,
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Total to Pay',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  color: AppTheme.text,
                ),
              ),
              Text(
                _refreshingQuote ? '...' : formatNaira(total),
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w900,
                  fontSize: 18,
                  color: AppTheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.primarySoft,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                const Icon(Icons.shield_outlined,
                    color: AppTheme.primary, size: 16),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Free cancellation within 2 minutes of order placement.',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryDark,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(fontSize: 13, color: AppTheme.muted),
        ),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: AppTheme.text,
          ),
        ),
      ],
    );
  }

  Widget _buildBottomCTA(double total) {
    final hasAddress = _deliveryAddress != null && _deliveryAddress!.isNotEmpty;
    final bool canPlace = hasAddress &&
        !_placingOrder &&
        !_refreshingQuote &&
        _quoteError == null &&
        (_currentQuote == null || _currentQuote!.canPlaceOrder);

    String buttonLabel = 'Place Order • ${formatNaira(total)}';
    VoidCallback? onPressed = _placeOrder;

    if (!hasAddress) {
      buttonLabel = 'Add Delivery Address';
      onPressed = _changeAddress;
    } else if (_quoteError != null) {
      buttonLabel = "Couldn't refresh prices — tap to retry";
      onPressed = _refreshQuote;
    } else if (_refreshingQuote && _currentQuote == null) {
      buttonLabel = 'Refreshing quote...';
      onPressed = null;
    } else if (_currentQuote != null && !_currentQuote!.canPlaceOrder) {
      final firstLineErr = _currentQuote!.lines
          .expand((l) => l.errors)
          .firstOrNull;
      final closedVendor = _currentQuote!.vendors.where((v) => !v.isOpen).firstOrNull;
      if (firstLineErr != null) {
        buttonLabel = firstLineErr;
      } else if (closedVendor != null) {
        buttonLabel = '${closedVendor.name} is closed';
      } else {
        buttonLabel = 'Cannot place order';
      }
      onPressed = null;
    }

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          top: BorderSide(color: AppTheme.border.withValues(alpha: 0.6)),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              12,
              16,
              MediaQuery.of(context).padding.bottom + 12,
            ),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _placingOrder ? null : onPressed,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primary,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor:
                      AppTheme.primary.withValues(alpha: 0.4),
                  disabledForegroundColor: Colors.white70,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppTheme.rMd),
                  ),
                ),
                child: _placingOrder
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                        ),
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (canPlace) ...[
                            const Icon(Icons.lock_outline_rounded, size: 18),
                            const SizedBox(width: 8),
                          ],
                          Flexible(
                            child: Text(
                              buttonLabel,
                              style: GoogleFonts.inter(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                              overflow: TextOverflow.ellipsis,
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

class _CheckoutStepBar extends StatelessWidget {
  final int currentStep; // 0=Cart, 1=Checkout, 2=Track

  const _CheckoutStepBar({required this.currentStep});

  @override
  Widget build(BuildContext context) {
    const steps = ['Cart', 'Review', 'Track'];
    return Row(
      children: List.generate(steps.length * 2 - 1, (i) {
        if (i.isOdd) {
          // Connector line
          final stepIndex = i ~/ 2;
          final isDone = stepIndex < currentStep;
          return Expanded(
            child: Container(
              height: 2,
              decoration: BoxDecoration(
                gradient: isDone
                    ? const LinearGradient(
                        colors: [AppTheme.primary, AppTheme.primary],
                      )
                    : null,
                color: isDone ? null : AppTheme.borderLight,
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          );
        }
        final stepIndex = i ~/ 2;
        final isActive = stepIndex == currentStep;
        final isDone = stepIndex < currentStep;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: isActive
                    ? AppTheme.primary
                    : isDone
                        ? AppTheme.primary.withValues(alpha: 0.15)
                        : AppTheme.borderLight,
                shape: BoxShape.circle,
              ),
              child: Center(
                child: isDone
                    ? const Icon(Icons.check_rounded,
                        color: AppTheme.primary, size: 14)
                    : Text(
                        '${stepIndex + 1}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: isActive ? Colors.white : AppTheme.muted,
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 4),
            Text(
              steps[stepIndex],
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: isActive ? AppTheme.primary : AppTheme.muted,
              ),
            ),
          ],
        );
      }),
    );
  }
}
