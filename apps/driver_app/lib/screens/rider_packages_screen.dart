import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/user_message.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api_config.dart';
import '../services/speedaf_rider_service.dart';

class RiderPackagesScreen extends StatefulWidget {
  const RiderPackagesScreen({super.key});

  @override
  State<RiderPackagesScreen> createState() => _RiderPackagesScreenState();
}

enum _PackageWorkflow { dispatch, delivery }

enum _PackageProvider { speedaf, dellyman, sharpCourier }

class _RiderPackagesScreenState extends State<RiderPackagesScreen> {
  _PackageWorkflow _selectedWorkflow = _PackageWorkflow.dispatch;
  _PackageProvider _selectedProvider = _PackageProvider.speedaf;

  final TextEditingController _codeController = TextEditingController();
  final TextEditingController _signerController = TextEditingController();
  final TextEditingController _remarksController = TextEditingController();

  Timer? _debounceTimer;

  final MobileScannerController _scannerController = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    facing: CameraFacing.back,
    torchEnabled: false,
  );

  bool _isProcessing = false;
  bool _isCameraActive = true;
  File? _podImageFile;
  Position? _currentPosition;

  Map<String, dynamic>? _checkedPackageDetails;
  bool _isCheckingDetails = false;

  int _todayDispatches = 0;
  int _todayDeliveries = 0;
  int _activeAssigned = 0;
  List<Map<String, dynamic>> _recentScans = [];
  bool _isLoadingHistory = false;

  List<Map<String, dynamic>> _assignedPackages = [];
  bool _isLoadingAssigned = false;
  String _selectedRouteProviderFilter = 'all';

  @override
  void initState() {
    super.initState();
    unawaited(_initScreenData());
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _scannerController.dispose();
    _codeController.dispose();
    _signerController.dispose();
    _remarksController.dispose();
    super.dispose();
  }

  void _onWaybillCodeChanged(String value) {
    final trimmed = value.trim();
    _debounceTimer?.cancel();
    if (trimmed.isEmpty) {
      setState(() => _checkedPackageDetails = null);
      return;
    }
    if (trimmed.length >= 4) {
      _debounceTimer = Timer(const Duration(milliseconds: 450), () {
        if (mounted && _codeController.text.trim() == trimmed) {
          _checkPackageDetails(trimmed);
        }
      });
    }
  }

  Future<void> _initScreenData() async {
    final token = context.read<AuthStore>().token;
    await SpeedafRiderService.instance.init();
    if (token != null && !SpeedafRiderService.instance.isConnected) {
      await SpeedafRiderService.instance.autoRefreshFromBackend(token, apiBase);
      if (mounted) setState(() {});
    }
    await _fetchCurrentLocation();
    unawaited(_loadBackendStatusAndHistory());
    unawaited(_loadAssignedPackages());
  }

  Future<void> _fetchCurrentLocation() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        final req = await Geolocator.requestPermission();
        if (req == LocationPermission.denied ||
            req == LocationPermission.deniedForever) {
          return;
        }
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium),
      );
      if (mounted) {
        setState(() => _currentPosition = pos);
      }
    } catch (_) {}
  }

  Future<void> _loadBackendStatusAndHistory() async {
    final token = context.read<AuthStore>().token;
    if (token == null) return;
    setState(() => _isLoadingHistory = true);

    try {
      final client = ApiClient(baseUrl: apiBase, authToken: token);

      // Load History & Summary
      final historyRes = await client.get('/driver/packages/history');
      final data = historyRes['data'] as Map<String, dynamic>?;
      if (data != null && mounted) {
        final summary = data['summary'] as Map<String, dynamic>? ?? {};
        final scans = (data['scans'] as List<dynamic>? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();

        setState(() {
          _todayDispatches = summary['today_dispatches'] as int? ?? 0;
          _todayDeliveries = summary['today_deliveries'] as int? ?? 0;
          _activeAssigned = summary['active_assigned'] as int? ?? 0;
          _recentScans = scans;
        });
      }
    } catch (e) {
      debugPrint('Error loading package status: $e');
    } finally {
      if (mounted) setState(() => _isLoadingHistory = false);
    }
  }

  Future<void> _loadAssignedPackages() async {
    final token = context.read<AuthStore>().token;
    if (token == null) return;
    setState(() => _isLoadingAssigned = true);

    try {
      final client = ApiClient(baseUrl: apiBase, authToken: token);
      final lat = _currentPosition?.latitude;
      final lng = _currentPosition?.longitude;
      final query = (lat != null && lng != null) ? '?lat=$lat&lng=$lng' : '';

      final res = await client.get('/driver/packages/assigned$query');
      final data = res['data'] as Map<String, dynamic>?;
      if (data != null && mounted) {
        final rawList = (data['packages'] as List<dynamic>? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();

        final seen = <String>{};
        final list = <Map<String, dynamic>>[];
        for (final pkg in rawList) {
          final prov = pkg['provider']?.toString().toLowerCase() ?? '';
          final code = (pkg['waybill_code'] ?? pkg['waybill'])?.toString().trim() ?? '';
          final key = '$prov:$code';
          if (key.length > 1 && seen.add(key)) {
            list.add(pkg);
          }
        }

        // Calculate / verify real-time proximity distance using Geolocator if rider position is present
        if (_currentPosition != null) {
          for (final pkg in list) {
            final pkgLat = (pkg['latitude'] ?? pkg['pkg_latitude'] ?? pkg['metadata']?['destination_lat']) as num?;
            final pkgLng = (pkg['longitude'] ?? pkg['pkg_longitude'] ?? pkg['metadata']?['destination_lng']) as num?;
            if (pkgLat != null && pkgLng != null) {
              final distMeters = Geolocator.distanceBetween(
                _currentPosition!.latitude,
                _currentPosition!.longitude,
                pkgLat.toDouble(),
                pkgLng.toDouble(),
              );
              pkg['distance_meters'] = distMeters;
              pkg['distance_km'] = (distMeters / 1000).toStringAsFixed(1);
              final distKm = distMeters / 1000;
              pkg['estimated_duration_mins'] = ((distKm / 25) * 60 + 3).round().clamp(1, 120);
            }
          }

          // Sort hierarchically: nearest stops first
          list.sort((a, b) {
            final distA = (a['distance_meters'] as num?) ?? double.infinity;
            final distB = (b['distance_meters'] as num?) ?? double.infinity;
            return distA.compareTo(distB);
          });
        }

        // Set sequential hierarchy numbers (Stop #1, Stop #2...)
        for (var i = 0; i < list.length; i++) {
          list[i]['stop_sequence'] = i + 1;
        }

        setState(() {
          _assignedPackages = list;
          _activeAssigned = list.length;
        });
      }
    } catch (e) {
      debugPrint('Error loading assigned packages: $e');
    } finally {
      if (mounted) setState(() => _isLoadingAssigned = false);
    }
  }

  String get _providerKey {
    switch (_selectedProvider) {
      case _PackageProvider.speedaf:
        return 'speedaf';
      case _PackageProvider.dellyman:
        return 'dellyman';
      case _PackageProvider.sharpCourier:
        return 'sharp_courier';
    }
  }

  String get _providerDisplayName {
    switch (_selectedProvider) {
      case _PackageProvider.speedaf:
        return 'SpeedAF';
      case _PackageProvider.dellyman:
        return 'Dellyman';
      case _PackageProvider.sharpCourier:
        return 'Sharp Courier';
    }
  }

  Future<void> _pickPodImage([ImageSource source = ImageSource.camera]) async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 82,
      );
      if (picked != null && mounted) {
        setState(() => _podImageFile = File(picked.path));
      }
    } catch (e) {
      _showSnackbar(userMessage(e, fallback: 'Failed to capture photo.'), isError: true);
    }
  }

  Future<Map<String, dynamic>?> _checkPackageDetails(String code) async {
    final token = context.read<AuthStore>().token;
    if (token == null || code.trim().isEmpty) return null;

    setState(() => _isCheckingDetails = true);
    try {
      final client = ApiClient(baseUrl: apiBase, authToken: token);
      final res = await client.post('/driver/packages/check', {
        'provider': _providerKey,
        'waybill_code': code.trim(),
      });

      if (res['status'] == 'success' && res['data'] is Map && mounted) {
        final data = Map<String, dynamic>.from(res['data'] as Map);
        setState(() {
          _checkedPackageDetails = data;
          final recName = data['recipient_name']?.toString();
          if (recName != null && recName.isNotEmpty && _signerController.text.trim().isEmpty) {
            _signerController.text = recName;
          }
        });
        return data;
      }
    } catch (e) {
      debugPrint('Package check error: $e');
    } finally {
      if (mounted) setState(() => _isCheckingDetails = false);
    }
    return null;
  }

  Future<void> _onBarcodeScanned(BarcodeCapture capture) async {
    if (_isProcessing) return;
    final barcodes = capture.barcodes;
    if (barcodes.isEmpty) return;
    final raw = barcodes.first.rawValue;
    if (raw == null || raw.trim().isEmpty) return;

    final code = raw.trim();
    if (_codeController.text == code) return;

    HapticFeedback.mediumImpact();
    setState(() => _codeController.text = code);

    // Fetch package details from provider API
    final details = await _checkPackageDetails(code);

    // If Dispatch workflow, auto-process on barcode scan passing fetched details
    if (_selectedWorkflow == _PackageWorkflow.dispatch) {
      await _processCurrentWorkflow(packageDetails: details);
    }
  }

  Future<void> _processCurrentWorkflow({Map<String, dynamic>? packageDetails}) async {
    final code = _codeController.text.trim();
    if (code.isEmpty) {
      _showSnackbar('Please scan or enter a tracking / waybill number.', isError: true);
      return;
    }

    if (_selectedWorkflow == _PackageWorkflow.delivery && _podImageFile == null) {
      _showSnackbar('Please take or upload a Proof of Delivery (POD) photo.', isError: true);
      return;
    }

    setState(() => _isProcessing = true);

    try {
      var resolvedDetails = packageDetails ?? _checkedPackageDetails;
      if (resolvedDetails == null && _selectedWorkflow == _PackageWorkflow.dispatch) {
        resolvedDetails = await _checkPackageDetails(code);
      }

      if (_selectedWorkflow == _PackageWorkflow.dispatch) {
        await _executeDispatchWorkflow(code, packageDetails: resolvedDetails);
      } else {
        await _executeDeliveryWorkflow(code);
      }
    } catch (e) {
      _showSnackbar(userMessage(e, fallback: 'Process failed. Please try again.'), isError: true);
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _executeDispatchWorkflow(String waybillCode, {Map<String, dynamic>? packageDetails}) async {
    final token = context.read<AuthStore>().token;
    if (token == null) {
      _showSnackbar('You must be logged in as rider.', isError: true);
      return;
    }

    // SPEEDAF DUAL API
    if (_selectedProvider == _PackageProvider.speedaf) {
      if (!SpeedafRiderService.instance.isConnected) {
        await SpeedafRiderService.instance.autoRefreshFromBackend(token, apiBase);
      }
      if (!SpeedafRiderService.instance.isConnected) {
        _showSnackbar('Please connect your SpeedAF rider account first.', isError: true);
        _showSpeedafLoginDialog();
        return;
      }

      // 1. Direct SpeedAF PDA API (Workflow 1)
      final speedafResult =
          await SpeedafRiderService.instance.dispatchScan(waybillCode);

      if (speedafResult['success'] != true) {
        final errorMsg = speedafResult['message']?.toString() ?? 'SpeedAF dispatch failed.';
        _showSnackbar('SpeedAF Error: $errorMsg', isError: true);
        _recordBackendDispatch(waybillCode, status: 'failed', remarks: errorMsg, packageDetails: packageDetails);
        return;
      }
    }

    // 2. Project Backend API (for SpeedAF audit + Dellyman + Sharp Courier)
    await _recordBackendDispatch(waybillCode, status: 'success', packageDetails: packageDetails);
  }

  Future<void> _recordBackendDispatch(
    String waybillCode, {
    required String status,
    String? remarks,
    Map<String, dynamic>? packageDetails,
  }) async {
    final token = context.read<AuthStore>().token;
    if (token == null) return;

    final client = ApiClient(baseUrl: apiBase, authToken: token);
    final details = packageDetails ?? _checkedPackageDetails;

    final res = await client.post('/driver/packages/dispatch', {
      'provider': _providerKey,
      'waybill_code': waybillCode,
      'status': status,
      'remarks': remarks ?? 'Scanned via Rider App',
      if (_currentPosition != null) ...{
        'latitude': _currentPosition!.latitude,
        'longitude': _currentPosition!.longitude,
      },
      if (details != null) ...{
        'customer_name': details['customer_name'],
        'recipient_name': details['recipient_name'],
        'recipient_phone': details['recipient_phone'],
        'origin_address': details['origin_address'],
        'destination_address': details['destination_address'],
        'item_weight': details['item_weight'],
      },
    });

    if (res['status'] == 'success') {
      final successMsg = res['message']?.toString() ?? 'Waybill $waybillCode assigned to you & marked Out for Delivery!';
      _showSnackbar(successMsg);
      _codeController.clear();
      _signerController.clear();
      _remarksController.clear();
      setState(() {
        _checkedPackageDetails = null;
      });
      unawaited(_loadBackendStatusAndHistory());
      unawaited(_loadAssignedPackages());
    } else {
      final errorMsg = res['message']?.toString() ?? 'Dispatch record failed.';
      _showSnackbar(errorMsg, isError: true);
    }
  }

  Future<void> _executeDeliveryWorkflow(String waybillCode) async {
    final token = context.read<AuthStore>().token;
    if (token == null) return;

    final imageFile = _podImageFile;
    if (imageFile == null) {
      _showSnackbar('POD photo is required for delivery confirmation.', isError: true);
      return;
    }

    String? speedafPhotoUrl;
    final signer = _signerController.text.trim().isNotEmpty
        ? _signerController.text.trim()
        : 'Customer';
    final lat = _currentPosition?.latitude ?? 0.0;
    final lng = _currentPosition?.longitude ?? 0.0;

    // SPEEDAF DUAL API
    if (_selectedProvider == _PackageProvider.speedaf) {
      if (!SpeedafRiderService.instance.isConnected) {
        await SpeedafRiderService.instance.autoRefreshFromBackend(token, apiBase);
      }
      if (!SpeedafRiderService.instance.isConnected) {
        _showSnackbar('Please connect your SpeedAF rider account first.', isError: true);
        _showSpeedafLoginDialog();
        return;
      }

      // 1. Direct SpeedAF Photo Upload
      try {
        final bytes = await imageFile.readAsBytes();
        speedafPhotoUrl = await SpeedafRiderService.instance.uploadPodPhoto(
          bytes,
          'pod_${DateTime.now().millisecondsSinceEpoch}.jpg',
        );

        // 2. Direct SpeedAF Sign & Deliver Add
        final deliverRes = await SpeedafRiderService.instance.deliverAndSign(
          waybillCode: waybillCode,
          photoUrl: speedafPhotoUrl,
          signer: signer,
          latitude: lat,
          longitude: lng,
        );

        if (deliverRes['success'] != true) {
          final errorMsg = deliverRes['message']?.toString() ?? 'SpeedAF sign delivery failed.';
          _showSnackbar('SpeedAF Error: $errorMsg', isError: true);
          await _recordBackendDelivery(
            waybillCode: waybillCode,
            imageFile: imageFile,
            signer: signer,
            lat: lat,
            lng: lng,
            speedafPhotoUrl: speedafPhotoUrl,
            status: 'failed',
            remarks: 'SpeedAF Error: $errorMsg',
          );
          return;
        }
      } catch (e) {
        final errorMsg = e.toString().replaceAll('Exception: ', '');
        _showSnackbar('SpeedAF Error: $errorMsg', isError: true);
        await _recordBackendDelivery(
          waybillCode: waybillCode,
          imageFile: imageFile,
          signer: signer,
          lat: lat,
          lng: lng,
          speedafPhotoUrl: speedafPhotoUrl,
          status: 'failed',
          remarks: 'SpeedAF Exception: $errorMsg',
        );
        return;
      }
    }

    // 3. Project Backend API (Uploads POD & confirms delivery)
    await _recordBackendDelivery(
      waybillCode: waybillCode,
      imageFile: imageFile,
      signer: signer,
      lat: lat,
      lng: lng,
      speedafPhotoUrl: speedafPhotoUrl,
      status: 'success',
      remarks: _remarksController.text.trim(),
    );
  }

  Future<void> _recordBackendDelivery({
    required String waybillCode,
    required File imageFile,
    required String signer,
    required double lat,
    required double lng,
    String? speedafPhotoUrl,
    required String status,
    String? remarks,
  }) async {
    final token = context.read<AuthStore>().token;
    if (token == null) return;

    try {
      final uri = Uri.parse('$apiBase/driver/packages/deliver');
      final request = http.MultipartRequest('POST', uri);
      request.headers['Authorization'] = 'Bearer $token';
      request.headers['Accept'] = 'application/json';

      request.fields['provider'] = _providerKey;
      request.fields['waybill_code'] = waybillCode;
      request.fields['signer_name'] = signer;
      request.fields['latitude'] = lat.toString();
      request.fields['longitude'] = lng.toString();
      request.fields['status'] = status;
      request.fields['remarks'] = remarks ?? _remarksController.text.trim();
      if (speedafPhotoUrl != null) {
        request.fields['photo_url'] = speedafPhotoUrl;
      }

      request.files.add(
        await http.MultipartFile.fromPath('photo', imageFile.path),
      );

      final streamedRes = await request.send();
      final res = await http.Response.fromStream(streamedRes);
      final data = jsonDecode(res.body) as Map<String, dynamic>;

      if (res.statusCode == 200 && data['status'] == 'success') {
        if (status == 'success') {
          _showSnackbar('Delivery confirmed for $waybillCode!');
          _codeController.clear();
          _signerController.clear();
          _remarksController.clear();
          setState(() {
            _podImageFile = null;
            _todayDeliveries++;
          });
        }
        unawaited(_loadBackendStatusAndHistory());
        unawaited(_loadAssignedPackages());
      } else {
        final msg = data['message']?.toString() ?? 'Delivery update failed.';
        _showSnackbar(msg, isError: true);
      }
    } catch (e) {
      debugPrint('Error recording backend delivery: $e');
      _showSnackbar(userMessage(e, fallback: 'Delivery recording failed. Please try again.'), isError: true);
    }
  }

  void _showSpeedafLoginDialog() {
    final userCtrl = TextEditingController(
      text: SpeedafRiderService.instance.session?.username ?? '',
    );
    final passCtrl = TextEditingController();
    bool loggingIn = false;
    String? dialogError;

    showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.lock_outline, color: AppTheme.primary),
                  ),
                  const SizedBox(width: 12),
                  const Text('SpeedAF Sign-in', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Enter your SpeedAF PDA credentials. Sign-in details are securely stored for automatic sign-in.',
                      style: TextStyle(fontSize: 13, color: AppTheme.muted),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: userCtrl,
                      decoration: InputDecoration(
                        labelText: 'SpeedAF Dispatcher Username',
                        hintText: 'e.g. 234267322',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        prefixIcon: const Icon(Icons.person_outline),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: passCtrl,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: 'SpeedAF Password',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        prefixIcon: const Icon(Icons.key_outlined),
                      ),
                    ),
                    if (dialogError != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        dialogError!,
                        style: const TextStyle(color: Colors.red, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: loggingIn ? null : () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: loggingIn
                      ? null
                      : () async {
                          final u = userCtrl.text.trim();
                          final p = passCtrl.text.trim();
                          if (u.isEmpty || p.isEmpty) {
                            setDialogState(() => dialogError = 'Please fill all fields.');
                            return;
                          }
                          final backendToken = context.read<AuthStore>().token;
                          setDialogState(() {
                            loggingIn = true;
                            dialogError = null;
                          });

                          try {
                            // 1. Direct SpeedAF Login
                            await SpeedafRiderService.instance.directLogin(u, p);

                            // 2. Save credentials to project backend
                            if (backendToken != null) {
                              final client = ApiClient(baseUrl: apiBase, authToken: backendToken);
                              await client.post('/driver/packages/speedaf/login', {
                                'username': u,
                                'password': p,
                              });
                            }

                            if (ctx.mounted) {
                              Navigator.pop(ctx);
                              _showSnackbar('SpeedAF connected successfully!');
                              setState(() {});
                            }
                          } catch (e) {
                            setDialogState(() {
                              loggingIn = false;
                              dialogError = e.toString().replaceAll('Exception: ', '');
                            });
                          }
                        },
                  child: loggingIn
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Sign In'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showSnackbar(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red.shade700 : AppTheme.primary,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isSpeedaf = _selectedProvider == _PackageProvider.speedaf;
    final isSpeedafConnected = SpeedafRiderService.instance.isConnected;
    final speedafSession = SpeedafRiderService.instance.session;

    return ResponsiveScaffold(
      body: Column(
        children: [
          // Header
          PremiumHeader(
            title: 'Package Management',
            subtitle: 'Scan & Confirm Deliveries',
            actions: [
              IconButton(
                onPressed: () {
                  setState(() => _isCameraActive = !_isCameraActive);
                },
                icon: Icon(
                  _isCameraActive ? Icons.videocam_outlined : Icons.videocam_off_outlined,
                  color: Colors.white,
                ),
                tooltip: 'Toggle Camera',
              ),
              IconButton(
                onPressed: _loadBackendStatusAndHistory,
                icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                tooltip: 'Refresh',
              ),
            ],
            bottom: SlideUpItem(
              index: 0,
              child: _buildSummaryMetrics(),
            ),
          ),

          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                // 1. Provider Switcher
                _buildProviderSelector(),
                const SizedBox(height: 12),

                // SpeedAF Status / Signin Banner
                if (isSpeedaf) ...[
                  _buildSpeedafAccountBanner(isSpeedafConnected, speedafSession),
                  const SizedBox(height: 12),
                ],

                // 2. Workflow Switcher (Dispatch vs Delivered)
                _buildWorkflowSelector(),
                const SizedBox(height: 16),

                // 3. Barcode Scanner Viewport
                if (_isCameraActive) ...[
                  _buildScannerViewport(),
                  const SizedBox(height: 16),
                ],

                // 4. Code Input & POD Details Card
                _buildInputForm(),
                const SizedBox(height: 24),

                // 5. Hierarchical Proximity Delivery Route
                _buildProximityDeliveryRouteSection(),
                const SizedBox(height: 24),

                // 6. Recent Scans Log
                _buildRecentScansSection(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryMetrics() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _buildMetricItem('Dispatched', '$_todayDispatches', Icons.local_shipping_outlined),
          Container(width: 1, height: 32, color: Colors.white.withValues(alpha: 0.3)),
          _buildMetricItem('In Bag', '$_activeAssigned', Icons.inventory_2_outlined),
          Container(width: 1, height: 32, color: Colors.white.withValues(alpha: 0.3)),
          _buildMetricItem('Delivered', '$_todayDeliveries', Icons.task_alt_rounded),
        ],
      ),
    );
  }

  Widget _buildMetricItem(String label, String value, IconData icon) {
    return Row(
      children: [
        Icon(icon, color: AppTheme.accent, size: 22),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w600)),
            Text(value, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900)),
          ],
        ),
      ],
    );
  }

  Widget _buildProviderSelector() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          _buildProviderTab(_PackageProvider.speedaf, 'SpeedAF', Icons.speed),
          _buildProviderTab(_PackageProvider.dellyman, 'Dellyman', Icons.delivery_dining),
          _buildProviderTab(_PackageProvider.sharpCourier, 'Sharp Courier', Icons.electric_bolt),
        ],
      ),
    );
  }

  Widget _buildProviderTab(_PackageProvider provider, String title, IconData icon) {
    final isSelected = _selectedProvider == provider;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _selectedProvider = provider),
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? AppTheme.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: isSelected ? Colors.white : AppTheme.muted),
              const SizedBox(width: 6),
              Text(
                title,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: isSelected ? Colors.white : AppTheme.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSpeedafAccountBanner(bool isConnected, SpeedafSession? session) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isConnected ? Colors.green.shade50 : Colors.amber.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isConnected ? Colors.green.shade200 : Colors.amber.shade300,
        ),
      ),
      child: Row(
        children: [
          Icon(
            isConnected ? Icons.check_circle : Icons.warning_amber_rounded,
            color: isConnected ? Colors.green.shade700 : Colors.amber.shade800,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isConnected
                      ? 'SpeedAF Rider: ${session?.dispatcherName} (${session?.username})'
                      : 'SpeedAF Account Not Connected',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: isConnected ? Colors.green.shade900 : Colors.amber.shade900,
                  ),
                ),
                Text(
                  isConnected
                      ? 'Site: ${session?.siteName} • Direct PDA API active'
                      : 'Sign in once to enable automatic background sign-in',
                  style: TextStyle(
                    fontSize: 11,
                    color: isConnected ? Colors.green.shade700 : Colors.amber.shade800,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: _showSpeedafLoginDialog,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              foregroundColor: isConnected ? Colors.green.shade800 : Colors.amber.shade900,
            ),
            child: Text(
              isConnected ? 'Switch' : 'Sign In',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWorkflowSelector() {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: _buildWorkflowTab(
              _PackageWorkflow.dispatch,
              '1. Out for Delivery',
              Icons.qr_code_scanner,
            ),
          ),
          Expanded(
            child: _buildWorkflowTab(
              _PackageWorkflow.delivery,
              '2. Delivered (POD)',
              Icons.camera_alt_outlined,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWorkflowTab(_PackageWorkflow workflow, String title, IconData icon) {
    final isSelected = _selectedWorkflow == workflow;
    return InkWell(
      onTap: () => setState(() => _selectedWorkflow = workflow),
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: isSelected ? AppTheme.primary : AppTheme.muted),
            const SizedBox(width: 6),
            Text(
              title,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w900 : FontWeight.w600,
                color: isSelected ? AppTheme.primary : AppTheme.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScannerViewport() {
    return Container(
      height: 220,
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.5), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Stack(
          alignment: Alignment.center,
          children: [
            MobileScanner(
              controller: _scannerController,
              onDetect: _onBarcodeScanned,
            ),
            // Target Reticle
            Container(
              width: 220,
              height: 110,
              decoration: BoxDecoration(
                border: Border.all(color: AppTheme.accent, width: 2),
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            // Scanner Controls
            Positioned(
              top: 10,
              right: 10,
              child: Row(
                children: [
                  IconButton(
                    style: IconButton.styleFrom(backgroundColor: Colors.black45),
                    icon: const Icon(Icons.flash_on, color: Colors.white, size: 18),
                    onPressed: () => _scannerController.toggleTorch(),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    style: IconButton.styleFrom(backgroundColor: Colors.black45),
                    icon: const Icon(Icons.cameraswitch, color: Colors.white, size: 18),
                    onPressed: () => _scannerController.switchCamera(),
                  ),
                ],
              ),
            ),
            Positioned(
              bottom: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'Point camera at $_providerDisplayName barcode / QR',
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInputForm() {
    final isDelivery = _selectedWorkflow == _PackageWorkflow.delivery;
    final details = _checkedPackageDetails;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Tracking / Waybill Details',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
              ),
              if (_isCheckingDetails)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _codeController,
            onChanged: _onWaybillCodeChanged,
            onSubmitted: (val) => _checkPackageDetails(val),
            decoration: InputDecoration(
              labelText: 'Tracking / Waybill Number',
              hintText: 'e.g. NG021289752329',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              prefixIcon: const Icon(Icons.tag),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_codeController.text.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.search, color: AppTheme.primary, size: 20),
                      tooltip: 'Lookup Provider Details',
                      onPressed: () => _checkPackageDetails(_codeController.text),
                    ),
                  if (_codeController.text.isNotEmpty)
                    IconButton(
                      icon: const Icon(Icons.clear, size: 20),
                      onPressed: () {
                        _debounceTimer?.cancel();
                        setState(() {
                          _codeController.clear();
                          _checkedPackageDetails = null;
                        });
                      },
                    ),
                ],
              ),
            ),
          ),
          if (details != null && details['found'] == true) ...[
            const SizedBox(height: 12),
            _buildPackagePreviewCard(details),
          ],
          if (isDelivery) ...[
            const SizedBox(height: 14),
            TextField(
              controller: _signerController,
              decoration: InputDecoration(
                labelText: 'Recipient / Signer Name',
                hintText: 'e.g. Justice Okon',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                prefixIcon: const Icon(Icons.person_pin_outlined),
              ),
            ),
            const SizedBox(height: 14),
            // POD Photo Card
            _buildPodPhotoPicker(),
            const SizedBox(height: 14),
            TextField(
              controller: _remarksController,
              decoration: InputDecoration(
                labelText: 'Delivery Remarks (Optional)',
                hintText: 'e.g. Handed to security / customer',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                prefixIcon: const Icon(Icons.notes),
              ),
            ),
          ],
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                elevation: 0,
              ),
              onPressed: _isProcessing ? null : _processCurrentWorkflow,
              child: _isProcessing
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(isDelivery ? Icons.check_circle_outline : Icons.local_shipping_outlined),
                        const SizedBox(width: 8),
                        Text(
                          isDelivery ? 'Confirm Delivery (POD)' : 'Assign & Mark Out for Delivery',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPackagePreviewCard(Map<String, dynamic> details) {
    final recipient = details['recipient_name']?.toString() ?? 'N/A';
    final phone = details['recipient_phone']?.toString();
    final address = details['destination_address']?.toString() ?? 'N/A';
    final weight = details['item_weight']?.toString();
    final provStatus = details['provider_status']?.toString();
    final isAssignedToOther = details['is_assigned_to_other'] == true;
    final isAssignedToMe = details['is_assigned_to_current_driver'] == true;
    final assignedRiderName = details['assigned_rider_name']?.toString();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.primary.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isAssignedToOther
                      ? Colors.orange.shade100
                      : (isAssignedToMe ? Colors.blue.shade100 : Colors.green.shade100),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  isAssignedToOther
                      ? 'ASSIGNED TO: ${(assignedRiderName != null && assignedRiderName.isNotEmpty) ? assignedRiderName.toUpperCase() : "OTHER RIDER"}'
                      : (isAssignedToMe ? 'ASSIGNED TO YOU' : 'READY FOR DISPATCH'),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: isAssignedToOther
                        ? Colors.orange.shade900
                        : (isAssignedToMe ? Colors.blue.shade900 : Colors.green.shade900),
                  ),
                ),
              ),
              const Spacer(),
              if (weight != null && weight.isNotEmpty)
                Text(
                  'Weight: $weight',
                  style: const TextStyle(fontSize: 11, color: AppTheme.muted, fontWeight: FontWeight.w600),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.person, size: 16, color: AppTheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  recipient + (phone != null && phone.isNotEmpty ? ' ($phone)' : ''),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.location_on_outlined, size: 16, color: Colors.redAccent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  address,
                  style: const TextStyle(color: AppTheme.muted, fontSize: 11),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          if (provStatus != null && provStatus.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Provider Status: $provStatus',
              style: const TextStyle(fontSize: 10, color: AppTheme.muted, fontStyle: FontStyle.italic),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPodPhotoPicker() {
    final file = _podImageFile;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Proof of Delivery Photo',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
              if (file != null)
                TextButton(
                  onPressed: () => setState(() => _podImageFile = null),
                  child: const Text('Retake', style: TextStyle(color: Colors.red, fontSize: 12)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (file != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.file(
                file,
                height: 140,
                width: double.infinity,
                fit: BoxFit.cover,
              ),
            )
          else
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _pickPodImage(ImageSource.camera),
                icon: const Icon(Icons.camera_alt, size: 18),
                label: const Text('Take Photo (POD)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRecentScansSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Recent Scans Activity',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
            if (_isLoadingHistory)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (_recentScans.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.border),
            ),
            child: const Text(
              'No packages scanned today yet.',
              style: TextStyle(color: AppTheme.muted, fontSize: 13),
            ),
          )
        else
          ..._recentScans.map((scan) {
            final isDeliv = scan['workflow_type'] == 'delivery';
            final code = scan['waybill_code']?.toString() ?? 'N/A';
            final prov = scan['provider']?.toString().toUpperCase() ?? '';
            final status = scan['status']?.toString() ?? 'success';

            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.border),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: isDeliv
                          ? Colors.green.withValues(alpha: 0.1)
                          : Colors.blue.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      isDeliv ? Icons.task_alt : Icons.local_shipping,
                      color: isDeliv ? Colors.green.shade700 : Colors.blue.shade700,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          code,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                        ),
                        if (scan['signer_name'] != null || scan['destination_address'] != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            [
                              if (scan['signer_name'] != null) scan['signer_name'].toString(),
                              if (scan['destination_address'] != null) scan['destination_address'].toString(),
                            ].join(' • '),
                            style: const TextStyle(color: Colors.black87, fontSize: 11, fontWeight: FontWeight.w600),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                        Text(
                          '$prov • ${isDeliv ? "Delivered" : "Assigned & Out for Delivery"}',
                          style: const TextStyle(color: AppTheme.muted, fontSize: 10),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: status == 'success'
                          ? Colors.green.withValues(alpha: 0.1)
                          : Colors.red.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      status.toUpperCase(),
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: status == 'success' ? Colors.green.shade700 : Colors.red.shade700,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _buildProximityDeliveryRouteSection() {
    final filtered = _assignedPackages.where((p) {
      if (_selectedRouteProviderFilter == 'all') return true;
      final prov = p['provider']?.toString().toLowerCase();
      if (_selectedRouteProviderFilter == 'speedaf') return prov == 'speedaf';
      if (_selectedRouteProviderFilter == 'dellyman') return prov == 'dellyman';
      if (_selectedRouteProviderFilter == 'sharp_courier') return prov == 'sharp_courier' || prov == 'sharp';
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.alt_route_rounded, color: AppTheme.primary, size: 20),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Proximity Delivery Sequence',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                    ),
                    Text(
                      _currentPosition != null
                          ? 'Hierarchical stops sorted nearest to you'
                          : 'Assigned packages in bag (${_assignedPackages.length})',
                      style: const TextStyle(fontSize: 11, color: AppTheme.muted),
                    ),
                  ],
                ),
              ],
            ),
            if (_isLoadingAssigned)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${_assignedPackages.length} in bag',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.primary,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),

        // Provider Filter chips if packages exist
        if (_assignedPackages.isNotEmpty) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildRouteFilterChip('all', 'All (${_assignedPackages.length})'),
                const SizedBox(width: 8),
                _buildRouteFilterChip(
                  'speedaf',
                  'SpeedAF (${_assignedPackages.where((p) => p['provider'] == 'speedaf').length})',
                ),
                const SizedBox(width: 8),
                _buildRouteFilterChip(
                  'dellyman',
                  'Dellyman (${_assignedPackages.where((p) => p['provider'] == 'dellyman').length})',
                ),
                const SizedBox(width: 8),
                _buildRouteFilterChip(
                  'sharp_courier',
                  'Sharp (${_assignedPackages.where((p) => p['provider'] == 'sharp_courier' || p['provider'] == 'sharp').length})',
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        if (filtered.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.border),
            ),
            child: Column(
              children: [
                Icon(Icons.inventory_2_outlined, size: 36, color: AppTheme.muted.withValues(alpha: 0.5)),
                const SizedBox(height: 8),
                Text(
                  _assignedPackages.isEmpty
                      ? 'No packages currently in bag.'
                      : 'No stops found for this provider filter.',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Scan packages in "1. Out for Delivery" workflow to build your proximity route.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.muted, fontSize: 11),
                ),
              ],
            ),
          )
        else
          ...filtered.map((pkg) => _buildHierarchicalStopCard(pkg)),
      ],
    );
  }

  Widget _buildRouteFilterChip(String key, String label) {
    final isSelected = _selectedRouteProviderFilter == key;
    return InkWell(
      onTap: () => setState(() => _selectedRouteProviderFilter = key),
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.primary : AppTheme.surfaceSubtle,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? AppTheme.primary : AppTheme.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: isSelected ? Colors.white : AppTheme.muted,
          ),
        ),
      ),
    );
  }

  Widget _buildHierarchicalStopCard(Map<String, dynamic> pkg) {
    final seq = pkg['stop_sequence'] as int? ?? 1;
    final isNext = seq == 1;
    final code = pkg['waybill_code']?.toString() ?? 'N/A';
    final prov = pkg['provider']?.toString().toUpperCase() ?? '';
    final recipient = pkg['signer_name']?.toString() ?? pkg['customer_name']?.toString() ?? 'Recipient';
    final phone = pkg['recipient_phone']?.toString();
    final address = pkg['destination_address']?.toString() ?? 'Destination address pending';
    final distKm = pkg['distance_km']?.toString();
    final durationMins = pkg['estimated_duration_mins']?.toString();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isNext ? AppTheme.primary.withValues(alpha: 0.4) : AppTheme.border,
          width: isNext ? 1.5 : 1.0,
        ),
        boxShadow: isNext
            ? [
                BoxShadow(
                  color: AppTheme.primary.withValues(alpha: 0.08),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ]
            : null,
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Stop Header: Sequence + Distance + Provider
            Row(
              children: [
                // Stop Sequence Badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: isNext ? AppTheme.primary : const Color(0xFF1E293B),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isNext) ...[
                        const Icon(Icons.near_me, color: Colors.white, size: 12),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        isNext ? 'STOP #1 (NEXT)' : 'STOP #$seq',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),

                // Distance Pill
                if (distKm != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: isNext ? Colors.green.shade50 : Colors.blue.shade50,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '📍 $distKm km${durationMins != null ? " • ~$durationMins min" : ""}',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: isNext ? Colors.green.shade900 : Colors.blue.shade900,
                      ),
                    ),
                  ),

                const Spacer(),

                // Provider Badge
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceSubtle,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Text(
                    prov,
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.muted,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Waybill Code & Copy
            Row(
              children: [
                Text(
                  code,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w900,
                    fontSize: 14,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: code));
                    _showSnackbar('Waybill $code copied to clipboard');
                  },
                  borderRadius: BorderRadius.circular(6),
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.copy_rounded, size: 14, color: AppTheme.muted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),

            // Recipient & Phone
            Row(
              children: [
                const Icon(Icons.person_pin_circle_outlined, size: 16, color: AppTheme.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    recipient,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (phone != null && phone.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () => _callRecipient(phone),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.green.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.phone, size: 12, color: Colors.green),
                          const SizedBox(width: 4),
                          Text(
                            phone,
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: Colors.green,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 4),

            // Address
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.location_on_outlined, size: 15, color: Colors.redAccent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    address,
                    style: const TextStyle(fontSize: 11, color: AppTheme.muted, height: 1.3),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Action Buttons Row
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isNext ? AppTheme.primary : const Color(0xFF0F172A),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      elevation: 0,
                    ),
                    onPressed: () => _selectAssignedPackageForDelivery(pkg),
                    icon: const Icon(Icons.task_alt, size: 16),
                    label: const Text('Deliver (POD)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: () => _launchDirections(address),
                  icon: const Icon(Icons.directions_outlined, size: 16),
                  label: const Text('Directions', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _selectAssignedPackageForDelivery(Map<String, dynamic> pkg) {
    final waybill = pkg['waybill_code']?.toString() ?? '';
    final providerStr = pkg['provider']?.toString().toLowerCase() ?? 'speedaf';
    final recipient = pkg['signer_name']?.toString() ?? pkg['customer_name']?.toString() ?? '';

    _PackageProvider prov = _PackageProvider.speedaf;
    if (providerStr == 'dellyman') prov = _PackageProvider.dellyman;
    if (providerStr == 'sharp_courier' || providerStr == 'sharp') prov = _PackageProvider.sharpCourier;

    setState(() {
      _selectedWorkflow = _PackageWorkflow.delivery;
      _selectedProvider = prov;
      _codeController.text = waybill;
      _signerController.text = recipient;
      _checkedPackageDetails = pkg;
    });

    _showSnackbar('Loaded Stop #${pkg['stop_sequence'] ?? 1} ($waybill) for delivery confirmation.');
  }

  Future<void> _launchDirections(String destination) async {
    final encoded = Uri.encodeComponent(destination);
    final googleMapsUrl = Uri.parse('https://www.google.com/maps/search/?api=1&query=$encoded');
    try {
      final launched = await launchUrl(googleMapsUrl, mode: LaunchMode.externalApplication);
      if (!launched) {
        final fallback = await launchUrl(googleMapsUrl, mode: LaunchMode.platformDefault);
        if (!fallback) {
          _showSnackbar('Could not open map navigation app.', isError: true);
        }
      }
    } catch (e) {
      _showSnackbar(userMessage(e, fallback: 'Error opening navigation.'), isError: true);
    }
  }

  Future<void> _callRecipient(String phone) async {
    final cleanPhone = phone.replaceAll(RegExp(r'[^\d+]'), '');
    if (cleanPhone.isEmpty) {
      _showSnackbar('No recipient phone number available.', isError: true);
      return;
    }
    final uri = Uri(scheme: 'tel', path: cleanPhone);
    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched) {
        final fallback = await launchUrl(uri, mode: LaunchMode.platformDefault);
        if (!fallback) {
          await Clipboard.setData(ClipboardData(text: cleanPhone));
          _showSnackbar('Phone number $cleanPhone copied to clipboard');
        }
      }
    } catch (e) {
      try {
        await Clipboard.setData(ClipboardData(text: cleanPhone));
        _showSnackbar('Phone number $cleanPhone copied to clipboard');
      } catch (_) {
        _showSnackbar(userMessage(e, fallback: 'Could not open phone dialer.'), isError: true);
      }
    }
  }
}
