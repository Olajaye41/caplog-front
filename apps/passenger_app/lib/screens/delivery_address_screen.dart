import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/theme.dart';
import 'package:core/widgets/address_picker.dart';
import 'package:core/services/places_service.dart';
import 'package:core/config.dart';
import 'package:core/user_message.dart';
import 'package:provider/provider.dart';
import '../api_config.dart';

class DeliveryAddressScreen extends StatefulWidget {
  final PlacesService? placesService;
  const DeliveryAddressScreen({super.key, this.placesService});

  @override
  State<DeliveryAddressScreen> createState() => _DeliveryAddressScreenState();
}

class _DeliveryAddressScreenState extends State<DeliveryAddressScreen> {
  final _searchCtrl = TextEditingController();
  final _focusNode = FocusNode();
  late final PlacesService _places;
  List<PlaceSuggestion> _suggestions = [];
  bool _searching = false;
  bool _loading = false;
  Timer? _debounce;

  // Merchant-order payload passed from checkout/merchant_profile_screen.dart
  Map<String, dynamic> _orderArgs = {};

  @override
  void initState() {
    super.initState();
    _places = widget.placesService ?? PlacesService(CoreConfig.googleMapsApiKey);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map<String, dynamic>) {
      _orderArgs = args;
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _focusNode.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _onChanged(String v) {
    _debounce?.cancel();
    if (v.trim().length < 2) {
      if (_suggestions.isNotEmpty) setState(() => _suggestions = []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 450), () async {
      if (!mounted) return;
      setState(() => _searching = true);
      try {
        final results = await _places.search(v);
        if (mounted) setState(() => _suggestions = results);
      } finally {
        if (mounted) setState(() => _searching = false);
      }
    });
  }

  void _selectSuggestion(PlaceSuggestion s) {
    _focusNode.unfocus();
    _proceed(address: s.placeName, lat: s.latitude, lng: s.longitude);
  }

  Future<void> _openMap() async {
    final result = await AddressPicker.show(context);
    if (result != null && mounted) {
      _proceed(
          address: result.placeName,
          lat: result.latitude,
          lng: result.longitude);
    }
  }

  /// Fetch ride options and navigate to RideSelectionScreen
  Future<void> _proceed(
      {required String address,
      required double lat,
      required double lng}) async {
    if (_orderArgs['select_only'] == true || _orderArgs['items'] == null) {
      Navigator.pop(context, {
        'delivery_address': address,
        'delivery_lat': lat,
        'delivery_lng': lng,
        'address': address,
        'lat': lat,
        'lng': lng,
      });
      return;
    }

    if (_loading) return;
    setState(() => _loading = true);

    try {
      final token = context.read<AuthStore>().token;
      final api = ApiClient(baseUrl: apiBase, authToken: token);

      // Use merchant's actual location if provided, else fallback to Lagos
      final pickupLat = _orderArgs['merchant_lat'] ?? 6.5244;
      final pickupLng = _orderArgs['merchant_lng'] ?? 3.3792;
      final pickupAddress =
          _orderArgs['merchant_address'] ?? 'Merchant Location';

      // Compute straight-line distance for fare estimation
      const toRad = pi / 180;
      final dLat = (lat - pickupLat) * toRad;
      final dLng = (lng - pickupLng) * toRad;
      final a = sin(dLat / 2) * sin(dLat / 2) +
          cos(pickupLat * toRad) *
              cos(lat * toRad) *
              sin(dLng / 2) *
              sin(dLng / 2);
      final distanceKm = 6371 * 2 * atan2(sqrt(a), sqrt(1 - a));

      final response = await api.get(
        '/rides/options?distance_km=${distanceKm.toStringAsFixed(2)}&pickup_lat=$pickupLat&pickup_lng=$pickupLng',
      );

      if (!mounted) return;

      Navigator.pushNamed(
        context,
        '/ride-select',
        arguments: {
          'response': response,
          'pickupAddress': pickupAddress,
          'dropoffAddress': address,
          'distance_km': distanceKm,
          'pickup': [
            pickupLng,
            pickupLat
          ], // [lng, lat] — matches RideSelectionScreen format
          'dropoff': [lng, lat],
          // Carry merchant order payload so the order can be placed after driver accepts
          'merchant_order': _orderArgs,
          'payment_method_id': _orderArgs['payment_method_id'],
          'delivery_address': address,
          'delivery_lat': lat,
          'delivery_lng': lng,
        },
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(userMessage(e, fallback: 'Failed to load delivery options'))),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(
        backgroundColor: AppTheme.bg,
        elevation: 0,
        title: const Text('Deliver to',
            style: TextStyle(fontWeight: FontWeight.w800)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Stack(
        children: [
          Column(
            children: [
              // Search bar + Map button
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Column(
                  children: [
                    TextField(
                      controller: _searchCtrl,
                      focusNode: _focusNode,
                      autofocus: true,
                      onChanged: _onChanged,
                      decoration: InputDecoration(
                        hintText: 'Search for delivery address...',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _searching
                            ? const Padding(
                                padding: EdgeInsets.all(12),
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : (_searchCtrl.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.close),
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      setState(() => _suggestions = []);
                                    },
                                  )
                                : null),
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _loading ? null : _openMap,
                      icon: const Icon(Icons.map_outlined,
                          color: AppTheme.primary),
                      label: const Text(
                        'Pick on Map',
                        style: TextStyle(
                            color: AppTheme.primary,
                            fontWeight: FontWeight.w600),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(
                            color: AppTheme.primary, width: 1.5),
                        minimumSize: const Size(double.infinity, 50),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppTheme.rMd),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const Divider(height: 1),

              // Results list
              Expanded(
                child: _suggestions.isEmpty
                    ? _buildEmptyState()
                    : ListView.separated(
                        itemCount: _suggestions.length,
                        separatorBuilder: (_, __) =>
                            const Divider(height: 1, indent: 60),
                        itemBuilder: (context, i) {
                          final s = _suggestions[i];
                          return ListTile(
                            leading: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: AppTheme.primarySoft,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(Icons.location_on_rounded,
                                  color: AppTheme.primary, size: 20),
                            ),
                            title: Text(
                              s.placeName,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 14),
                            ),
                            subtitle: Text(
                              s.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                            onTap: () => _selectSuggestion(s),
                          );
                        },
                      ),
              ),
            ],
          ),

          // Full-screen loading overlay while fetching ride options
          if (_loading)
            Container(
              color: Colors.black38,
              child: const Center(
                child: Card(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 32, vertical: 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text('Finding delivery options...',
                            style: TextStyle(fontWeight: FontWeight.w600)),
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

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.location_searching_rounded,
              size: 64, color: AppTheme.muted.withValues(alpha: 0.4)),
          const SizedBox(height: 16),
          const Text(
            'Search for your delivery address',
            style:
                TextStyle(color: AppTheme.muted, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          const Text(
            'or pick a point on the map',
            style: TextStyle(color: AppTheme.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
