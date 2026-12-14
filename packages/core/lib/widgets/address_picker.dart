import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:geolocator/geolocator.dart';
import '../services/places_service.dart';
import '../theme.dart';
import '../config.dart';

/// Full-screen map picker for precise location selection.
/// Uses a full-screen Navigator push to avoid platform-view jank in bottom sheets.
class AddressPicker extends StatefulWidget {
  final String? initialAddress;
  final double? initialLat;
  final double? initialLng;

  const AddressPicker({
    super.key,
    this.initialAddress,
    this.initialLat,
    this.initialLng,
  });

  static Future<PlaceSuggestion?> show(
    BuildContext context, {
    String? initialAddress,
    double? initialLat,
    double? initialLng,
  }) {
    return Navigator.of(context).push<PlaceSuggestion>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => AddressPicker(
          initialAddress: initialAddress,
          initialLat: initialLat,
          initialLng: initialLng,
        ),
      ),
    );
  }

  @override
  State<AddressPicker> createState() => _AddressPickerState();
}

class _AddressPickerState extends State<AddressPicker> {
  late final PlacesService _placesService;
  final _searchCtrl = TextEditingController();
  final _focusNode = FocusNode();

  GoogleMapController? _map;
  LatLng? _currentPos;
  String? _currentAddress;
  List<PlaceSuggestion> _suggestions = [];
  bool _isSearching = false;
  Timer? _debounce;
  bool _isMapIdle = true;
  bool _permissionGranted = false;

  @override
  void initState() {
    super.initState();
    _placesService = PlacesService(CoreConfig.googleMapsApiKey);
    _currentPos = LatLng(
      widget.initialLat ?? 6.5244,
      widget.initialLng ?? 3.3792,
    );
    _currentAddress = widget.initialAddress;
    _searchCtrl.text = _currentAddress ?? '';
    _checkPermission();
  }

  Future<void> _checkPermission() async {
    final status = await Permission.locationWhenInUse.request();
    if (mounted) setState(() => _permissionGranted = status.isGranted);
  }

  Future<void> _goToCurrentLocation() async {
    if (!_permissionGranted) {
      final status = await Permission.locationWhenInUse.request();
      if (!status.isGranted) return;
      setState(() => _permissionGranted = true);
    }
    try {
      final pos = await Geolocator.getCurrentPosition();
      _map?.animateCamera(
          CameraUpdate.newLatLngZoom(LatLng(pos.latitude, pos.longitude), 16));
    } catch (e) {
      debugPrint('Error getting location: $e');
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _focusNode.dispose();
    _debounce?.cancel();
    _map?.dispose();
    super.dispose();
  }

  void _onSearchChanged(String val) {
    _debounce?.cancel();
    if (val.trim().length < 3) {
      if (_suggestions.isNotEmpty) setState(() => _suggestions = []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 500), () async {
      if (!mounted) return;
      setState(() => _isSearching = true);
      try {
        final results = await _placesService.search(
          val,
          proximityLat: _currentPos?.latitude,
          proximityLon: _currentPos?.longitude,
        );
        if (mounted) setState(() => _suggestions = results);
      } catch (e) {
        debugPrint('Search error: $e');
      } finally {
        if (mounted) setState(() => _isSearching = false);
      }
    });
  }

  Future<void> _onSuggestionTap(PlaceSuggestion suggestion) async {
    unawaited(HapticFeedback.lightImpact());
    _focusNode.unfocus();
    setState(() {
      _currentPos = LatLng(suggestion.latitude, suggestion.longitude);
      _currentAddress = suggestion.placeName;
      _searchCtrl.text = suggestion.placeName;
      _suggestions = [];
    });
    _map?.animateCamera(CameraUpdate.newLatLngZoom(_currentPos!, 16));
  }

  Future<void> _onCameraIdle() async {
    if (_currentPos == null || !mounted) return;
    setState(() => _isMapIdle = true);
    unawaited(HapticFeedback.selectionClick());
    try {
      final suggestion = await _placesService.reverseGeocode(
        _currentPos!.longitude,
        _currentPos!.latitude,
      );
      if (suggestion != null && mounted) {
        setState(() {
          _currentAddress = suggestion.placeName;
          _searchCtrl.text = suggestion.placeName;
        });
      }
    } catch (e) {
      debugPrint('Reverse geocode error: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);

    return Scaffold(
      backgroundColor: Colors.white,
      // Use a thin translucent app bar so the map occupies max space
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.close, color: AppTheme.text),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Set Business Location',
          style: TextStyle(
              fontWeight: FontWeight.w800, color: AppTheme.text, fontSize: 16),
        ),
      ),
      body: Column(
        children: [
          // Search bar
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: TextField(
              controller: _searchCtrl,
              focusNode: _focusNode,
              onChanged: _onSearchChanged,
              decoration: InputDecoration(
                hintText: 'Search for address...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _isSearching
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: CircularProgressIndicator(strokeWidth: 2),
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
          ),

          // Map + overlays
          Expanded(
            child: Stack(
              children: [
                // Map fills all space
                Positioned.fill(
                  child: GoogleMap(
                    initialCameraPosition:
                        CameraPosition(target: _currentPos!, zoom: 15),
                    onMapCreated: (c) => _map = c,
                    myLocationEnabled: _permissionGranted,
                    myLocationButtonEnabled: false,
                    zoomControlsEnabled: false,
                    compassEnabled: false,
                    rotateGesturesEnabled: false,
                    tiltGesturesEnabled: false,
                    onCameraMove: (pos) {
                      // No setState here — just track position, avoids rebuild during drag
                      _currentPos = pos.target;
                      if (_isMapIdle) _isMapIdle = false;
                    },
                    onCameraIdle: _onCameraIdle,
                  ),
                ),

                // Center pin — use IgnorePointer so touches pass through to map
                IgnorePointer(
                  child: Align(
                    alignment: Alignment.center,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 40),
                      child: Icon(
                        Icons.location_on_rounded,
                        size: 52,
                        color: AppTheme.primary,
                        shadows: const [
                          Shadow(blurRadius: 8, color: Colors.black26)
                        ],
                      ),
                    ),
                  ),
                ),

                // Suggestions overlay — only rendered when results exist
                if (_suggestions.isNotEmpty)
                  Positioned.fill(
                    child: Material(
                      color: Colors.white,
                      child: ListView.separated(
                        itemCount: _suggestions.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final s = _suggestions[index];
                          return ListTile(
                            leading: const Icon(Icons.location_on_outlined,
                                color: AppTheme.muted),
                            title: Text(s.placeName,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600)),
                            subtitle: Text(s.label),
                            onTap: () => _onSuggestionTap(s),
                          );
                        },
                      ),
                    ),
                  ),

                // GPS button
                Positioned(
                  right: 16,
                  bottom: 16,
                  child: FloatingActionButton.small(
                    onPressed: _goToCurrentLocation,
                    backgroundColor: Colors.white,
                    elevation: 4,
                    child:
                        const Icon(Icons.my_location, color: AppTheme.primary),
                  ),
                ),
              ],
            ),
          ),

          // Confirm button
          Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + mq.padding.bottom),
            child: ElevatedButton(
              onPressed: _currentAddress == null
                  ? null
                  : () {
                      Navigator.pop(
                        context,
                        PlaceSuggestion(
                          label: _currentAddress!,
                          placeName: _currentAddress!,
                          longitude: _currentPos!.longitude,
                          latitude: _currentPos!.latitude,
                        ),
                      );
                    },
              child: const Text('Confirm Location'),
            ),
          ),
        ],
      ),
    );
  }
}
