import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/config.dart';
import 'package:core/map/route_layer.dart';
import 'package:core/services/directions_service.dart';
import 'package:core/services/places_service.dart';
import 'package:core/theme.dart';
import 'package:core/user_message.dart';
import 'package:core/utils/safe_map.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/painting.dart' as painting;
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:geolocator/geolocator.dart' hide Position;
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api_config.dart';
import 'package:core/ui_primitives.dart';
import 'marketplace_hub_screen.dart';

const _paystackOpenChannelId = 'paystack-open-channel';

enum _HomeMode { logistics, marketplace }

class PassengerHomeScreen extends StatefulWidget {
  const PassengerHomeScreen({super.key});

  static const String homeModePrefKey = 'passenger_home_mode';

  /// Preload the persisted home mode into memory so the home screen displays
  /// the user's preferred mode (Logistics or Marketplace) immediately without flicker.
  static Future<void> preloadHomeMode() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(homeModePrefKey);
      if (saved == 'marketplace') {
        _PassengerHomeScreenState._persistedHomeMode = _HomeMode.marketplace;
      } else if (saved == 'logistics') {
        _PassengerHomeScreenState._persistedHomeMode = _HomeMode.logistics;
      }
    } catch (_) {
      // Ignore storage errors
    }
  }

  /// Exposed for testing
  @visibleForTesting
  static void resetPersistedModeForTesting({bool isMarketplace = false}) {
    _PassengerHomeScreenState._persistedHomeMode =
        isMarketplace ? _HomeMode.marketplace : _HomeMode.logistics;
  }

  @override
  State<PassengerHomeScreen> createState() => _PassengerHomeScreenState();
}

enum _Stage { location, package, payment }

class _PassengerHomeScreenState extends State<PassengerHomeScreen> {
  final _placesService = PlacesService(CoreConfig.googleMapsApiKey);
  final _pickupCtrl = TextEditingController();
  final _destCtrl = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  final _packageDescCtrl = TextEditingController();
  final _recipientNameCtrl = TextEditingController();
  final _recipientPhoneCtrl = TextEditingController();
  final _instructionsCtrl = TextEditingController();
  final FocusNode _pickupFocus = FocusNode();
  final FocusNode _destFocus = FocusNode();
  bool _roundTrip = false;
  bool _lastFocusedPickup = true;
  bool _selectingLocation = false;
  bool _mapIdleInFlight = false;

  // Dual-mode home state
  static _HomeMode _persistedHomeMode = _HomeMode.logistics;
  _HomeMode _homeMode = _persistedHomeMode;

  void _setHomeMode(_HomeMode mode) {
    if (_homeMode == mode) return;
    setState(() {
      _homeMode = mode;
    });
    _persistedHomeMode = mode;
    _saveHomeModePreference(mode);
  }

  Future<void> _loadHomeModePreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(PassengerHomeScreen.homeModePrefKey);
      if (saved != null) {
        final mode = saved == 'marketplace'
            ? _HomeMode.marketplace
            : _HomeMode.logistics;
        _persistedHomeMode = mode;
        if (mounted && _homeMode != mode) {
          setState(() {
            _homeMode = mode;
          });
        }
      }
    } catch (_) {
      // Ignore storage errors
    }
  }

  Future<void> _saveHomeModePreference(_HomeMode mode) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        PassengerHomeScreen.homeModePrefKey,
        mode == _HomeMode.marketplace ? 'marketplace' : 'logistics',
      );
    } catch (_) {
      // Ignore storage errors
    }
  }

  // Map sizing & pin state (use ui.Size to avoid conflict with Map Size)
  ui.Size? _mapSize;
  ScreenCoordinate? _pinScreenCoordinate;
  static const double _pinIconWidth = 36.0;
  static const double _pinIconHeight = 48.0;
  final GlobalKey _searchCardKey = GlobalKey();
  static const double _searchCardOverlap = 50.0;
  static const double _defaultSearchCardHeight = 220.0;
  double _searchCardHeight = 0.0;
  _Stage _currentStage = _Stage.location;

  // Typed as Map<String, String> to match _buildPaymentOption and _loadPaymentMethods
  List<Map<String, String>> _paymentMethods = [];
  String? _selectedPaymentId = _paystackOpenChannelId;

  GoogleMapController? _map;
  LatLng? _lastCameraTarget;
  Uint8List? _carMarkerImage;
  BitmapDescriptor? _carMarkerIcon;
  double? _markerIconSize;
  Set<Marker> _driverMarkers = const <Marker>{};
  Set<Marker> _routeMarkers = const <Marker>{};
  Set<Polyline> _routePolylines = const <Polyline>{};

  List<double>? _pickup;
  List<double>? _dest;
  bool _isRequesting = false;
  bool _displayingRoute = false;

  static const _savedPlacesKey = 'saved_places';
  List<PlaceSuggestion> _savedPlaces = const [];
  bool _loadingSavedPlaces = false;
  String? _savedPlacesError;

  List<PlaceSuggestion> _pickupSuggestions = const [];
  List<PlaceSuggestion> _destSuggestions = const [];
  Timer? _pickupDebounce;
  Timer? _destDebounce;
  bool _isSearchingPickup = false;
  bool _isSearchingDest = false;
  Timer? _mapIdleDebounce;
  Timer? _driverLocationPollTimer;
  List<List<double>> _driverCoordinates = const [];
  List<Map<String, dynamic>> _nearbyDrivers = const [];

  int? _trackedRideId;
  String? _currentRideStatus;

  @override
  void initState() {
    super.initState();
    _pickupFocus.addListener(_handleLocationFieldFocus);
    _destFocus.addListener(_handleLocationFieldFocus);
    _loadHomeModePreference();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadPaymentMethods();
      _loadSavedPlaces();
    });
  }

  /// Get coordinates for a city name. Returns Calabar, Nigeria coordinates by default.
  LatLng _getCityCoordinates(String? city) {
    if (city == null || city.isEmpty) {
      return const LatLng(4.9504, 8.3273); // Calabar, Nigeria (default)
    }

    final cityLower = city.toLowerCase().trim();
    const cityMap = <String, LatLng>{
      'calabar': LatLng(4.9504, 8.3273),
      'lagos': LatLng(6.5244, 3.3792),
      'abuja': LatLng(9.0765, 7.3986),
      'port harcourt': LatLng(4.8156, 7.0498),
      'portharcourt': LatLng(4.8156, 7.0498),
      'kano': LatLng(12.0022, 8.5919),
      'ibadan': LatLng(7.3775, 3.9470),
      'kaduna': LatLng(10.5105, 7.4165),
      'enugu': LatLng(6.5244, 7.5105),
      'warri': LatLng(5.5167, 5.7500),
      'benin city': LatLng(6.3350, 5.6037),
      'benin': LatLng(6.3350, 5.6037),
      'jos': LatLng(9.9167, 8.8833),
      'ilorin': LatLng(8.4966, 4.5425),
      'abeokuta': LatLng(7.1475, 3.3619),
      'maiduguri': LatLng(11.8333, 13.1500),
      'zaria': LatLng(11.1119, 7.7253),
      'aba': LatLng(5.1066, 7.3667),
      'akure': LatLng(7.2571, 5.2058),
      'bauchi': LatLng(10.3158, 9.8442),
      'sokoto': LatLng(13.0622, 5.2339),
      'onitsha': LatLng(6.1667, 6.7833),
      'uyo': LatLng(5.0378, 7.9085),
    };

    return cityMap[cityLower] ??
        const LatLng(4.9504, 8.3273); // Default to Calabar
  }

  /// Get the user's registered city from their profile
  String? _getUserCity() {
    final auth = context.read<AuthStore>();
    final user = auth.user;
    if (user == null) return null;

    final profile = user['profile'];
    if (profile is Map) {
      final city = profile['city'];
      if (city is String && city.isNotEmpty) {
        return city;
      }
    }
    return null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final width = MediaQuery.of(context).size.width;
    final size = width < 360 ? 64.0 : 80.0;
    if (_markerIconSize != size) {
      _markerIconSize = size;
      _carMarkerImage = null;
      _carMarkerIcon = null;
      unawaited(_updateDriverAnnotations());
    }
  }

  void _handleLocationFieldFocus() {
    if (_pickupFocus.hasFocus) {
      _lastFocusedPickup = true;
      _selectingLocation = true;
    } else if (_destFocus.hasFocus) {
      _lastFocusedPickup = false;
      _selectingLocation = true;
    }
    if (!mounted) return;
    setState(() {});
  }

  void _setStage(_Stage stage) {
    setState(() {
      _currentStage = stage;
      if (stage != _Stage.location) {
        _selectingLocation = false;
      }
    });
  }

  void _maybeAdvanceStageToPackage() {
    if (_locationsReady && _currentStage == _Stage.location) {
      _setStage(_Stage.package);
    }
  }

  @override
  void dispose() {
    _pickupDebounce?.cancel();
    _destDebounce?.cancel();
    _mapIdleDebounce?.cancel();
    _driverLocationPollTimer?.cancel();
    _pickupCtrl.dispose();
    _destCtrl.dispose();
    _packageDescCtrl.dispose();
    _recipientNameCtrl.dispose();
    _recipientPhoneCtrl.dispose();
    _instructionsCtrl.dispose();
    _pickupFocus.removeListener(_handleLocationFieldFocus);
    _destFocus.removeListener(_handleLocationFieldFocus);
    _pickupFocus.dispose();
    _destFocus.dispose();
    super.dispose();
  }

  Future<void> _onMapCreated(GoogleMapController map) async {
    _map = map;

    // Use pickup if available, otherwise use registered city coordinates
    if (_pickup != null && _pickup!.length >= 2) {
      _lastCameraTarget = LatLng(_pickup![1], _pickup![0]);
      await _flyTo(_pickup![0], _pickup![1], zoom: 14);
    } else {
      // Get user's registered city or default to Calabar
      final cityCoords = _getCityCoordinates(_getUserCity());
      _lastCameraTarget = cityCoords;
      await _flyTo(cityCoords.longitude, cityCoords.latitude, zoom: 13);
    }
  }

  Future<void> _previewRoute() async {
    if (_map == null || _pickup == null || _dest == null || _displayingRoute) {
      return;
    }

    // Validate coordinates
    if (_pickup!.length < 2 || _dest!.length < 2) {
      return;
    }

    final pickupLon = _pickup![0];
    final pickupLat = _pickup![1];
    final destLon = _dest![0];
    final destLat = _dest![1];

    // Validate coordinate ranges
    if (pickupLat < -90 ||
        pickupLat > 90 ||
        destLat < -90 ||
        destLat > 90 ||
        pickupLon < -180 ||
        pickupLon > 180 ||
        destLon < -180 ||
        destLon > 180) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Invalid location coordinates')),
        );
      }
      return;
    }

    setState(() => _displayingRoute = true);
    final directions = DirectionsService(CoreConfig.googleMapsApiKey);
    try {
      final route = await directions.getRoute(
        fromLon: pickupLon,
        fromLat: pickupLat,
        toLon: destLon,
        toLat: destLat,
      );
      final overlay = RouteLayer.buildRoute(route.coordinates);
      if (!mounted) return;
      setState(() {
        _routeMarkers = overlay.markers;
        _routePolylines = overlay.polylines;
      });
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              userMessage(
                err,
                fallback: 'Unable to preview route. Please try again.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _displayingRoute = false);
      }
    }
  }

  void _clearRouteOverlays() {
    if (!mounted) return;
    setState(() {
      _routeMarkers = const <Marker>{};
      _routePolylines = const <Polyline>{};
    });
  }

  Future<void> _openRideSelection() async {
    if (_isRequesting || !_canRequestDelivery) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final distanceKm = _computeDistanceKm();
    if (distanceKm == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Unable to determine delivery distance. Please try again.',
            ),
          ),
        );
      }
      return;
    }

    final instructions = _instructionsCtrl.text.trim();
    final instructionsValue = instructions.isEmpty ? null : instructions;

    setState(() => _isRequesting = true);
    try {
      final auth = context.read<AuthStore>();
      final api = ApiClient(baseUrl: apiBase, authToken: auth.token);
      final response = await api.get(
        '/rides/options?distance_km=$distanceKm&pickup_lat=${_pickup?[1]}&pickup_lng=${_pickup?[0]}',
      );

      if (!mounted) return;

      await Navigator.pushNamed(
        context,
        '/ride-select',
        arguments: {
          'response': response,
          'pickupAddress': _pickupCtrl.text.trim(),
          'dropoffAddress': _destCtrl.text.trim(),
          'distance_km': distanceKm,
          'pickup': _pickup,
          'dropoff': _dest,
          'package_description': _packageDescCtrl.text.trim(),
          'recipient_name': _recipientNameCtrl.text.trim(),
          'recipient_phone': _recipientPhoneCtrl.text.trim(),
          'delivery_instructions': instructionsValue,
          'round_trip': _roundTrip,
          'payment_method_id': _selectedPaymentId,
        },
      );
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              userMessage(
                err,
                fallback: 'Unable to open delivery selection. Please try again.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isRequesting = false);
      }
    }
  }

  double? _computeDistanceKm() {
    final pickup = _pickup;
    final dest = _dest;
    if (pickup == null ||
        dest == null ||
        pickup.length < 2 ||
        dest.length < 2) {
      return null;
    }
    final meters = Geolocator.distanceBetween(
      pickup[1],
      pickup[0],
      dest[1],
      dest[0],
    );
    if (meters.isNaN || meters.isInfinite) return null;
    return meters / 1000;
  }

  List<PlaceSuggestion> _sortByProximity(
    List<PlaceSuggestion> suggestions,
    double? originLon,
    double? originLat,
  ) {
    if (originLon == null || originLat == null) return suggestions;
    if (suggestions.length <= 1) return suggestions;
    final sorted = List<PlaceSuggestion>.from(suggestions);
    sorted.sort((a, b) {
      final aMeters = Geolocator.distanceBetween(
        originLat,
        originLon,
        a.latitude,
        a.longitude,
      );
      final bMeters = Geolocator.distanceBetween(
        originLat,
        originLon,
        b.latitude,
        b.longitude,
      );
      return aMeters.compareTo(bMeters);
    });
    return sorted;
  }

  LatLng _fallbackSearchOrigin() {
    return _lastCameraTarget ?? _getCityCoordinates(_getUserCity());
  }

  void _onPickupChanged(String value) {
    _pickupDebounce?.cancel();
    _pickupDebounce = Timer(const Duration(milliseconds: 350), () async {
      if (!mounted) return;
      if (value.trim().length < 3) {
        setState(() => _pickupSuggestions = const []);
        return;
      }
      setState(() => _isSearchingPickup = true);
      try {
        final origin = _pickup != null && _pickup!.length >= 2
            ? LatLng(_pickup![1], _pickup![0])
            : _fallbackSearchOrigin();
        final result = await _placesService.search(
          value,
          proximityLon: origin.longitude,
          proximityLat: origin.latitude,
        );
        if (mounted) {
          setState(() {
            _pickupSuggestions = _sortByProximity(
              result,
              origin.longitude,
              origin.latitude,
            );
          });
        }
      } catch (_) {
        if (mounted) {
          setState(() => _pickupSuggestions = const []);
        }
      } finally {
        if (mounted) {
          setState(() => _isSearchingPickup = false);
        }
      }
    });
  }

  void _onDestinationChanged(String value) {
    _destDebounce?.cancel();
    _destDebounce = Timer(const Duration(milliseconds: 350), () async {
      if (!mounted) return;
      if (value.trim().length < 3) {
        setState(() => _destSuggestions = const []);
        return;
      }
      setState(() => _isSearchingDest = true);
      try {
        final origin = _pickup != null && _pickup!.length >= 2
            ? LatLng(_pickup![1], _pickup![0])
            : _fallbackSearchOrigin();
        final result = await _placesService.search(
          value,
          proximityLon: origin.longitude,
          proximityLat: origin.latitude,
        );
        if (mounted) {
          setState(() {
            _destSuggestions = _sortByProximity(
              result,
              origin.longitude,
              origin.latitude,
            );
          });
        }
      } catch (_) {
        if (mounted) {
          setState(() => _destSuggestions = const []);
        }
      } finally {
        if (mounted) {
          setState(() => _isSearchingDest = false);
        }
      }
    });
  }

  Future<void> _handleDestinationSubmitted() async {
    if (_dest == null && _destSuggestions.isNotEmpty) {
      await _selectDestination(_destSuggestions.first);
    }
    _maybeAdvanceStageToPackage();
    if (mounted) {
      FocusScope.of(context).unfocus();
    }
  }

  Future<void> _pickRecipientContact() async {
    final status = await FlutterContacts.permissions.request(PermissionType.read);
    if (status != PermissionStatus.granted &&
        status != PermissionStatus.limited) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Contacts permission denied')),
      );
      return;
    }

    final contacts = await FlutterContacts.getAll(
      properties: {ContactProperty.phone},
    );
    final phoneContacts = contacts.where((c) => c.phones.isNotEmpty).toList();
    if (phoneContacts.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No contacts with phone numbers found')),
      );
      return;
    }

    if (!mounted) return;
    final selected = await showModalBottomSheet<Contact>(
      context: context,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.rLg),
      ),
      builder: (context) {
        return SafeArea(
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: phoneContacts.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final contact = phoneContacts[index];
              final number = contact.phones.first.number;
              return ListTile(
                leading: const Icon(Icons.contact_phone_outlined),
                title: Text(contact.displayName ?? number),
                subtitle: Text(number),
                onTap: () => Navigator.pop(context, contact),
              );
            },
          ),
        );
      },
    );

    if (!mounted || selected == null) return;
    final phone =
        selected.phones.isNotEmpty ? selected.phones.first.number.trim() : '';
    if (phone.isEmpty) return;
    setState(() {
      _recipientPhoneCtrl.text = phone;
      if (_recipientNameCtrl.text.trim().isEmpty) {
        _recipientNameCtrl.text = selected.displayName ?? '';
      }
    });
  }

  Future<void> _useCurrentLocation() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Location services are off.')),
        );
        return;
      }
      final permission = await Geolocator.requestPermission();
      if (!mounted) return;
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Location permission denied')),
        );
        return;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          timeLimit: Duration(seconds: 10),
        ),
      );
      if (!mounted) return;

      // Check accuracy and warn user if poor
      if (position.accuracy > 50) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Location accuracy is low (±${position.accuracy.toInt()}m). Address may not be precise.',
              ),
              duration: const Duration(seconds: 3),
            ),
          );
        }
      }

      final coords = [position.longitude, position.latitude];
      setState(() {
        _pickup = coords;
        _pickupCtrl.text = 'Finding address...';
        _pickupSuggestions = const [];
      });
      final label = await _labelForCoordinate(coords[0], coords[1]);
      if (mounted && _pickup == coords) {
        setState(() {
          _pickupCtrl.text = label;
        });
      }
      await _flyTo(coords[0], coords[1], zoom: 15);
      await _loadNearbyDrivers();
      _maybeAdvanceStageToPackage();
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              userMessage(
                err,
                fallback: 'Unable to fetch location. Please try again.',
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> _selectPickup(PlaceSuggestion suggestion) async {
    final coords = [suggestion.longitude, suggestion.latitude];
    setState(() {
      _pickup = coords;
      _pickupCtrl.text = suggestion.placeName;
      _pickupSuggestions = const [];
    });
    await _flyTo(coords[0], coords[1], zoom: 15);
    await _loadNearbyDrivers();
    _maybeAdvanceStageToPackage();
  }

  Future<void> _selectDestination(PlaceSuggestion suggestion) async {
    final coords = [suggestion.longitude, suggestion.latitude];
    setState(() {
      _dest = coords;
      _destCtrl.text = suggestion.placeName;
      _destSuggestions = const [];
    });
    await _previewRoute();
    if (_lastFocusedPickup) {
      await _loadNearbyDrivers();
    }
    _maybeAdvanceStageToPackage();
  }

  Future<void> _showSavedLocations() async {
    await _loadSavedPlaces();
    if (!mounted) return;
    final selected = await showModalBottomSheet<PlaceSuggestion>(
      context: context,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.rLg),
      ),
      builder: (context) {
        return SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  const Text(
                    'Saved places',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () async {
                      Navigator.pop(context);
                      await Navigator.pushNamed(context, '/saved');
                      await _loadSavedPlaces();
                    },
                    child: const Text('Manage'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_loadingSavedPlaces)
                const ShimmerLoader(height: 56, radius: AppTheme.rMd)
              else if (_savedPlacesError != null)
                Text(
                  _savedPlacesError!,
                  style: const TextStyle(color: Colors.redAccent),
                )
              else if (_savedPlaces.isEmpty)
                SurfaceCard(
                  padding: const EdgeInsets.all(14),
                  color: AppTheme.primarySoft,
                  radius: 16,
                  child: const Text(
                    'No saved places yet. Add one from the Saved Places page.',
                    style: TextStyle(color: AppTheme.muted),
                  ),
                )
              else
                ..._savedPlaces.map(
                  (place) => ListTile(
                    leading: const Icon(Icons.place_outlined),
                    title: Text(place.label),
                    subtitle: Text(place.placeName),
                    onTap: () => Navigator.pop(context, place),
                  ),
                ),
            ],
          ),
        );
      },
    );
    if (selected != null) {
      await _selectDestination(selected);
    }
  }

  Future<void> _loadSavedPlaces() async {
    if (!mounted) return;
    setState(() {
      _loadingSavedPlaces = true;
      _savedPlacesError = null;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_savedPlacesKey);
      if (raw == null || raw.isEmpty) {
        if (!mounted) return;
        setState(() {
          _savedPlaces = const [];
          _loadingSavedPlaces = false;
        });
        return;
      }
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final items = <PlaceSuggestion>[];
        for (final entry in decoded) {
          if (entry is Map) {
            final map = Map<String, dynamic>.from(entry);
            final label = map['label']?.toString() ?? 'Saved place';
            final address = map['address']?.toString() ?? '';
            final lat = (map['latitude'] as num?)?.toDouble();
            final lng = (map['longitude'] as num?)?.toDouble();
            if (lat != null && lng != null) {
              items.add(
                PlaceSuggestion(
                  label: label,
                  placeName: address.isNotEmpty ? address : label,
                  longitude: lng,
                  latitude: lat,
                ),
              );
            }
          }
        }
        if (!mounted) return;
        setState(() {
          _savedPlaces = items;
          _loadingSavedPlaces = false;
        });
        return;
      }
      if (!mounted) return;
      setState(() => _loadingSavedPlaces = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _savedPlacesError = userMessage(e, fallback: 'Unable to load saved places right now.');
        _loadingSavedPlaces = false;
      });
    }
  }

  Future<void> _loadNearbyDrivers() async {
    if (_pickup == null) return;
    final requestPickup = List<double>.from(_pickup!);
    List<List<double>> coordinates = [];
    try {
      final auth = context.read<AuthStore>();
      final token = auth.token;
      final query =
          '/drivers/nearby?lng=${_pickup![0]}&lat=${_pickup![1]}&radius_km=10';
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      final res = await api.get(query);
      final drivers = safeMap(res)['drivers'];
      final nearbyList = (drivers as List<dynamic>?)
              ?.map((item) {
                final driver = safeMap(item);
                final id = driver['id']?.toString();
                final location = safeMap(driver['location']);
                final lng = (location['lng'] as num?)?.toDouble();
                final lat = (location['lat'] as num?)?.toDouble();
                if (lng != null && lat != null) {
                  return {
                    'id': id ?? '${lng}_$lat',
                    'lng': lng,
                    'lat': lat,
                  };
                }
                return null;
              })
              .whereType<Map<String, dynamic>>()
              .toList() ??
          const [];

      final sliced = nearbyList.take(4).toList();
      coordinates = sliced.map((d) => [d['lng'] as double, d['lat'] as double]).toList();
      if (!mounted) return;
      setState(() {
        _nearbyDrivers = sliced;
        _driverCoordinates = coordinates;
      });
    } catch (_) {
      coordinates = const [];
      if (mounted) {
        setState(() {
          _nearbyDrivers = const [];
          _driverCoordinates = const [];
        });
      }
    }
    final currentPickup = _pickup;
    if (currentPickup == null ||
        currentPickup.length < 2 ||
        currentPickup[0] != requestPickup[0] ||
        currentPickup[1] != requestPickup[1]) {
      return;
    }
    await _updateDriverAnnotations();
    _startDriverLocationPolling();
  }

  void _startDriverLocationPolling() {
    _driverLocationPollTimer?.cancel();
    _driverLocationPollTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _loadNearbyDrivers(),
    );
  }

  void _stopDriverLocationPolling() {
    _driverLocationPollTimer?.cancel();
    _driverLocationPollTimer = null;
  }

  Future<void> _updateDriverAnnotations() async {
    if (_map == null) return;
    if (_nearbyDrivers.isEmpty && _driverCoordinates.isEmpty) {
      if (!mounted) return;
      setState(() => _driverMarkers = const <Marker>{});
      return;
    }
    final icon = await _ensureCarMarkerIcon();
    final markers = _nearbyDrivers.isNotEmpty
        ? _nearbyDrivers.map((driver) {
            final id = driver['id'];
            final lat = driver['lat'] as double;
            final lng = driver['lng'] as double;
            return Marker(
              markerId: MarkerId('nearby_driver_$id'),
              position: LatLng(lat, lng),
              icon: icon,
              anchor: const Offset(0.5, 0.5),
            );
          }).toSet()
        : _driverCoordinates.asMap().entries.map((entry) {
            final idx = entry.key;
            final coord = entry.value;
            return Marker(
              markerId: MarkerId('nearby_driver_$idx'),
              position: LatLng(coord[1], coord[0]),
              icon: icon,
              anchor: const Offset(0.5, 0.5),
            );
          }).toSet();
    if (!mounted) return;
    setState(() => _driverMarkers = markers);
  }

  Future<Uint8List> _ensureCarMarkerImage() async {
    if (_carMarkerImage != null) return _carMarkerImage!;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final iconSize = (_markerIconSize ?? 80.0);
    final size = ui.Size(iconSize, iconSize);
    final center = ui.Offset(size.width / 2, size.height / 2);
    final shadowPaint = Paint()
      ..color = const Color(0x331667D3)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, iconSize * 0.12);
    canvas.drawCircle(center, iconSize * 0.38, shadowPaint);

    final circlePaint = Paint()..color = AppTheme.primary;
    canvas.drawCircle(center, iconSize * 0.34, circlePaint);

    final icon = Icons.two_wheeler;
    final textPainter = painting.TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          color: AppTheme.surface,
          fontSize: iconSize * 0.45,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    textPainter.paint(
      canvas,
      center - ui.Offset(textPainter.width / 2, textPainter.height / 2),
    );

    final image = await recorder.endRecording().toImage(
          size.width.toInt(),
          size.height.toInt(),
        );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    _carMarkerImage = (bytes ?? ByteData(0)).buffer.asUint8List();
    return _carMarkerImage!;
  }

  Future<BitmapDescriptor> _ensureCarMarkerIcon() async {
    if (_carMarkerIcon != null) return _carMarkerIcon!;
    final bytes = await _ensureCarMarkerImage();
    _carMarkerIcon = BitmapDescriptor.bytes(bytes);
    return _carMarkerIcon!;
  }

  Future<void> _flyTo(double lon, double lat, {double zoom = 13.5}) async {
    if (_map == null) return;
    await _map!.animateCamera(
      CameraUpdate.newLatLngZoom(LatLng(lat, lon), zoom),
    );
  }

  Future<void> _handleMapTap(LatLng position) async {
    if (!_isLocationFieldFocused && !_selectingLocation) return;
    final map = _map;
    if (map == null) return;
    setState(() {
      _selectingLocation = true;
      _lastCameraTarget = position;
    });
    _retainLocationFocus();
    await map.animateCamera(CameraUpdate.newLatLng(position));
  }

  void _handleMapIdle() {
    if (!_isLocationFieldFocused && !_selectingLocation) return;
    _mapIdleDebounce?.cancel();
    _mapIdleDebounce = Timer(const Duration(milliseconds: 400), () async {
      if (!mounted) return;
      if (_mapIdleInFlight) return;
      final target = _lastCameraTarget;
      if (target == null) return;
      _mapIdleInFlight = true;
      try {
        await _applyLocationFromMapSelection(
          target,
          _centerScreenCoordinate(),
          isBackgroundIdle: true,
        );
      } finally {
        if (mounted) {
          _mapIdleInFlight = false;
        }
      }
    });
  }

  Future<void> _applyLocationFromMapSelection(
    LatLng point,
    ScreenCoordinate screenCoordinate, {
    bool isBackgroundIdle = false,
  }) async {
    // If we've already moved past the location selection stage,
    // ignore any background geocoding results or idle updates.
    if (_currentStage != _Stage.location) return;

    final lon = point.longitude;
    final lat = point.latitude;
    final label = await _labelForCoordinate(lon, lat);
    if (!mounted || _currentStage != _Stage.location) return;

    setState(() {
      _pinScreenCoordinate = screenCoordinate;
      if (_lastFocusedPickup) {
        _pickup = [lon, lat];
        // Only update text if the field doesn't have focus or if specifically requested by a non-background action
        if (!_pickupFocus.hasFocus || !isBackgroundIdle) {
          _pickupCtrl.text = label;
        }
      } else {
        _dest = [lon, lat];
        // Only update text if the field doesn't have focus or if specifically requested by a non-background action
        if (!_destFocus.hasFocus || !isBackgroundIdle) {
          _destCtrl.text = label;
        }
      }
    });

    // Don't trigger heavy route previews for background idle updates if
    // it's just a minor movement, only refresh if it's the explicit confirmation.
    if (!isBackgroundIdle) {
      await _previewRoute();
      if (_lastFocusedPickup) {
        await _loadNearbyDrivers();
      }
    }
  }

  Future<String> _labelForCoordinate(double lon, double lat) async {
    final fallback = '${lat.toStringAsFixed(5)}, ${lon.toStringAsFixed(5)}';
    try {
      final suggestion = await _placesService.reverseGeocode(lon, lat);
      if (suggestion != null) {
        return suggestion.placeName.isNotEmpty
            ? suggestion.placeName
            : suggestion.label;
      }
    } catch (_) {
      // ignore
    }
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isTablet = width >= 760 && width < 1200;
    final isDesktop = width >= 1200;
    final auth = context.watch<AuthStore>();
    final firstName = () {
      final user = auth.user;
      if (user == null) return 'there';
      final name = (user['name'] as String?) ?? '';
      return name.split(' ').first.isEmpty ? 'there' : name.split(' ').first;
    }();

    // Render current mode view with smooth animated transition
    final Widget content;
    if (_homeMode == _HomeMode.marketplace) {
      content = KeyedSubtree(
        key: const ValueKey('home_mode_marketplace'),
        child: Scaffold(
          backgroundColor: AppTheme.bg,
          body: Column(
            children: [
              // Gradient header (same style as logistics)
              Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [AppTheme.primaryDark, AppTheme.primary],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _greetingFor(firstName),
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  const Text(
                                    'What are you shopping for?',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            GestureDetector(
                              onTap: () => Navigator.pushNamed(context, '/notifications'),
                              child: Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.15),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.notifications_none_rounded,
                                  color: Colors.white,
                                  size: 22,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        // Mode toggle with onDark glassmorphic styling
                        ModePillToggle(
                          labels: const ['Logistics', 'Marketplace'],
                          icons: const [
                            Icons.local_shipping_rounded,
                            Icons.storefront_rounded,
                          ],
                          selectedIndex: 1,
                          onDark: true,
                          onChanged: (i) {
                            if (i == 0) _setHomeMode(_HomeMode.logistics);
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Marketplace content
              const Expanded(
                child: MarketplaceHubScreen(embeddedMode: true),
              ),
            ],
          ),
        ),
      );
    } else {
      content = KeyedSubtree(
        key: const ValueKey('home_mode_logistics'),
        child: ResponsiveScaffold(
          fullBleed: true,
          body: SafeArea(
            child: Form(
              key: _formKey,
              child: isDesktop
                  ? _buildWideLayout(context, panelWidth: 460)
                  : isTablet
                      ? _buildWideLayout(context, panelWidth: 390)
                      : _buildMobileLayout(context),
            ),
          ),
        ),
      );
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 240),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        return FadeTransition(opacity: animation, child: child);
      },
      child: content,
    );
  }

  String _greetingFor(String name) {
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good morning'
        : hour < 17
            ? 'Good afternoon'
            : 'Good evening';
    return '$greeting, $name 👋';
  }

  Widget _buildMapSurface() {
    if (kIsWeb && CoreConfig.googleMapsApiKey.isEmpty) {
      return LayoutBuilder(
        builder: (context, constraints) {
          return Container(
            color: const Color(0xFFE8ECE9),
            child: Stack(
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _WebMapGridPainter(),
                  ),
                ),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppTheme.primary,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: AppTheme.primary.withValues(alpha: 0.35),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.navigation_rounded,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: AppTheme.shadowSm,
                        ),
                        child: Text(
                          _pickupCtrl.text.isNotEmpty
                              ? _pickupCtrl.text
                              : 'Lagos, Nigeria',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.text,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = ui.Size(
          constraints.maxWidth,
          constraints.maxHeight,
        );
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _updateMapSize(size),
        );
        return GoogleMap(
          key: const ValueKey('home-map'),
          initialCameraPosition: CameraPosition(
            target: _pickup != null && _pickup!.length >= 2
                ? LatLng(_pickup![1], _pickup![0])
                : _getCityCoordinates(_getUserCity()),
            zoom: 13,
          ),
          myLocationEnabled: true,
          myLocationButtonEnabled: false,
          zoomControlsEnabled: false,
          markers: {
            ..._routeMarkers,
            ..._driverMarkers,
          },
          polylines: _routePolylines,
          onMapCreated: _onMapCreated,
          onTap: _handleMapTap,
          onCameraMove: (position) {
            _lastCameraTarget = position.target;
            if (_isLocationFieldFocused || _selectingLocation) {
              if (!_selectingLocation) {
                setState(() {
                  _selectingLocation = true;
                });
              }
            }
          },
          onCameraIdle: _handleMapIdle,
        );
      },
    );
  }

  Widget _buildMobileLayout(BuildContext context) {
    _scheduleSearchCardHeightMeasurement();
    final searchCardHeight =
        _searchCardHeight > 0 ? _searchCardHeight : _defaultSearchCardHeight;
    final mapTopOffset = max(0.0, searchCardHeight - _searchCardOverlap);
    final mapSize = _mapSize;
    final pinCoordinate = _pinScreenCoordinate;
    final showPin = _currentStage == _Stage.location &&
        _selectingLocation &&
        mapSize != null &&
        pinCoordinate != null;
    final safeMapSize = mapSize ?? ui.Size.zero;
    final safePinCoordinate = ScreenCoordinate(
      x: (safeMapSize.width / 2).round(),
      y: (safeMapSize.height / 2).round(),
    );
    final pinLeft = showPin
        ? ((safePinCoordinate.x.toDouble() - _pinIconWidth / 2)
            .clamp(0.0, max(0.0, safeMapSize.width - _pinIconWidth))
            .toDouble())
        : 0.0;
    final pinTop = showPin
        ? ((safePinCoordinate.y.toDouble() - _pinIconHeight)
            .clamp(0.0, max(0.0, safeMapSize.height - _pinIconHeight))
            .toDouble())
        : 0.0;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: mapTopOffset,
          bottom: 0,
          child: _buildMapSurface(),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: _buildSearchCard(context),
        ),
        if (showPin)
          Positioned(
            left: pinLeft,
            top: mapTopOffset + pinTop,
            child: IgnorePointer(
              child: BounceIn(
                duration: const Duration(milliseconds: 500),
                child: const Icon(
                  Icons.location_pin,
                  size: _pinIconHeight,
                  color: AppTheme.primary,
                ),
              ),
            ),
          ),
        if (_selectingLocation && _currentStage == _Stage.location)
          Positioned(
            left: 0,
            right: 0,
            bottom: 24,
            child: _buildMapSelectionOverlay(),
          ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_trackedRideId != null && _currentRideStatus != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Chip(
                      avatar: const Icon(Icons.delivery_dining, size: 18),
                      label: Text(
                        'Delivery #$_trackedRideId - $_currentRideStatus',
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildWideLayout(BuildContext context, {required double panelWidth}) {
    final mapSize = _mapSize;
    final pinCoordinate = _pinScreenCoordinate;
    final showPin = _currentStage == _Stage.location &&
        _selectingLocation &&
        mapSize != null &&
        pinCoordinate != null;
    final safeMapSize = mapSize ?? ui.Size.zero;
    final safePinCoordinate = ScreenCoordinate(
      x: (safeMapSize.width / 2).round(),
      y: (safeMapSize.height / 2).round(),
    );
    final pinLeft = showPin
        ? ((safePinCoordinate.x.toDouble() - _pinIconWidth / 2)
            .clamp(0.0, max(0.0, safeMapSize.width - _pinIconWidth))
            .toDouble())
        : 0.0;
    final pinTop = showPin
        ? ((safePinCoordinate.y.toDouble() - _pinIconHeight)
            .clamp(0.0, max(0.0, safeMapSize.height - _pinIconHeight))
            .toDouble())
        : 0.0;
    return Row(
      children: [
        Container(
          width: panelWidth,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                AppTheme.secondary,
                AppTheme.primary,
              ],
            ),
          ),
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildBrandHeader(),
              const SizedBox(height: 16),
              ModePillToggle(
                labels: const ['Logistics', 'Marketplace'],
                icons: const [
                  Icons.local_shipping_rounded,
                  Icons.storefront_rounded,
                ],
                selectedIndex: 0,
                onDark: true,
                onChanged: (i) {
                  if (i == 1) _setHomeMode(_HomeMode.marketplace);
                },
              ),
              const SizedBox(height: 16),
              Expanded(
                child: _buildSearchCard(
                  context,
                  maxCardHeightFactor: 1,
                  panelMode: true,
                ),
              ),
              if (_trackedRideId != null && _currentRideStatus != null) ...[
                const SizedBox(height: 12),
                Chip(
                  avatar: const Icon(Icons.delivery_dining, size: 18),
                  label: Text(
                    'Delivery #$_trackedRideId - $_currentRideStatus',
                  ),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: _buildMapSurface(),
              ),
              if (showPin)
                Positioned(
                  left: pinLeft,
                  top: pinTop,
                  child: IgnorePointer(
                    child: BounceIn(
                      duration: const Duration(milliseconds: 500),
                      child: const Icon(
                        Icons.location_pin,
                        size: _pinIconHeight,
                        color: AppTheme.primary,
                      ),
                    ),
                  ),
                ),
              if (_selectingLocation && _currentStage == _Stage.location)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 24,
                  child: _buildMapSelectionOverlay(),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMapSelectionOverlay() {
    return SlideUpItem(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 580),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(AppTheme.rLg),
                border: Border.all(
                  color: AppTheme.primary.withValues(alpha: 0.1),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.primary.withValues(alpha: 0.12),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                  ...AppTheme.shadowLg,
                ],
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isCompact = constraints.maxWidth < 420;
                  final isVeryCompact = constraints.maxWidth < 340;

                  return Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _lastFocusedPickup ? 'PICKUP' : 'DESTINATION',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.5,
                                color: AppTheme.primary.withValues(alpha: 0.6),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _lastFocusedPickup
                                  ? 'Set pickup point'
                                  : 'Destination point',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                color: AppTheme.text,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: _cancelMapSelection,
                        style: OutlinedButton.styleFrom(
                          padding: EdgeInsets.symmetric(
                            horizontal: isCompact ? 10 : 16,
                          ),
                          minimumSize: Size(isCompact ? 40 : 64, 44),
                        ),
                        child: Text(isVeryCompact ? 'X' : 'Cancel'),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        onPressed: _confirmMapSelection,
                        icon: const Icon(Icons.check_circle_outline, size: 18),
                        label: Text(isVeryCompact
                            ? 'Set'
                            : isCompact
                                ? 'Confirm'
                                : 'Confirm location'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primary,
                          foregroundColor: Colors.white,
                          elevation: 2,
                          padding: EdgeInsets.symmetric(
                            horizontal: isCompact ? 12 : 20,
                            vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBrandHeader() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.surface.withValues(alpha: 0.18)),
      ),
      child: const Row(
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: AppTheme.secondary,
            child: Icon(Icons.local_shipping, color: AppTheme.surface),
          ),
          SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'CAPLOG Deliveries',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    color: AppTheme.surface,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'Place New Order',
                  style: TextStyle(color: AppTheme.primarySoft, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchCard(
    BuildContext context, {
    double maxCardHeightFactor = 0.5,
    bool panelMode = false,
  }) {
    final showLocationInputs = _currentStage == _Stage.location;
    final showPackageSection = _currentStage == _Stage.package;
    final showPaymentSection = _currentStage == _Stage.payment;
    final maxCardHeight =
        MediaQuery.of(context).size.height * maxCardHeightFactor;

    return Container(
      key: _searchCardKey,
      width: double.infinity,
      constraints: BoxConstraints(maxHeight: maxCardHeight),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: panelMode
            ? BorderRadius.circular(AppTheme.rXl)
            : const BorderRadius.only(
                bottomLeft: Radius.circular(30),
                bottomRight: Radius.circular(30),
              ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 30,
            offset: const Offset(0, 15),
          ),
          BoxShadow(
            color: AppTheme.primary.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        children: [
          // Background accent gradient at the very top
          if (!panelMode)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 4,
              child: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [AppTheme.primary, AppTheme.accent],
                  ),
                ),
              ),
            ),

          Padding(
            padding: EdgeInsets.fromLTRB(
              panelMode ? 20 : 18,
              panelMode ? 18 : 24, // extra padding for top accent
              panelMode ? 20 : 18,
              12, // smaller bottom padding for the handle
            ),
            child: SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!panelMode) ...[
                    ModePillToggle(
                      labels: const ['Logistics', 'Marketplace'],
                      icons: const [
                        Icons.local_shipping_rounded,
                        Icons.storefront_rounded,
                      ],
                      selectedIndex: 0,
                      onChanged: (i) {
                        if (i == 1) _setHomeMode(_HomeMode.marketplace);
                      },
                    ),
                    const SizedBox(height: 16),
                  ],
                  _buildStageIndicator(),
                  const SizedBox(height: 20),
                  if (showLocationInputs) _buildLocationInputs(context),
                  if (showPackageSection) ...[
                    _buildSectionHeader(
                      'Parcel info',
                      _backToLocationStage,
                      trailing: _packageStageComplete
                          ? ElevatedButton(
                              onPressed: _confirmPackageDetails,
                              style: ElevatedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 0),
                                minimumSize: const Size(0, 32),
                              ),
                              child: const Text('Next'),
                            )
                          : null,
                    ),
                    const SizedBox(height: 16),
                    _buildDetailField(
                      controller: _packageDescCtrl,
                      label: 'What is inside?',
                      hint: 'e.g. Documents, Electronics, Food',
                      icon: Icons.inventory_2_outlined,
                      validator: (_) => null,
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: _buildDetailField(
                            controller: _recipientNameCtrl,
                            label: 'Recipient',
                            hint: 'Full name',
                            icon: Icons.person_outline,
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _buildDetailField(
                            controller: _recipientPhoneCtrl,
                            label: 'Phone',
                            hint: '080...',
                            icon: Icons.phone_outlined,
                            keyboardType: TextInputType.phone,
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Required';
                              }
                              final digitsOnly =
                                  value.replaceAll(RegExp(r'\D'), '');
                              if (digitsOnly.length < 10 ||
                                  digitsOnly.length > 15) {
                                return 'Invalid phone number';
                              }
                              return null;
                            },
                            suffix: IconButton(
                              icon: const Icon(Icons.contact_page_outlined,
                                  size: 20),
                              onPressed: _pickRecipientContact,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _buildDetailField(
                      controller: _instructionsCtrl,
                      label: 'Rider instructions',
                      hint: 'Notes for pickup or delivery...',
                      icon: Icons.note_alt_outlined,
                      textInputAction: TextInputAction.done,
                      maxLines: 2,
                      validator: (_) => null,
                      onChanged: (_) => setState(() {}),
                      onFieldSubmitted: (_) => _confirmPackageDetails(),
                    ),
                  ],
                  if (showPaymentSection) ...[
                    const Divider(height: 40),
                    _buildPaymentSection(),
                  ],

                  // Footer section
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton.icon(
                        onPressed: () =>
                            Navigator.pushNamed(context, '/merchants'),
                        icon: const Icon(Icons.storefront_rounded, size: 16),
                        label: const Text('Place an order'),
                        style: TextButton.styleFrom(
                          foregroundColor: AppTheme.primary,
                          textStyle: const TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 13),
                        ),
                      ),
                      if (showLocationInputs) _PromoBadge(),
                    ],
                  ),

                  // Bottom drag handle visual
                  if (!panelMode) ...[
                    const SizedBox(height: 12),
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: AppTheme.border.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _confirmPackageDetails() {
    if (!_packageStageComplete) return;
    _setStage(_Stage.payment);
    FocusScope.of(context).unfocus();
  }

  void _backToLocationStage() {
    _setStage(_Stage.location);
    _focusLocationInputs();
  }

  void _backToPackageStage() {
    _setStage(_Stage.package);
  }

  void _focusLocationInputs() {
    FocusScope.of(context).requestFocus(_pickupFocus);
  }

  Widget _buildStageIndicator() {
    return Row(
      children: [
        _StageItem(
          label: 'Route',
          icon: Icons.map_outlined,
          active: _currentStage == _Stage.location,
          done: _currentStage == _Stage.package ||
              _currentStage == _Stage.payment,
        ),
        _StageConnector(
            done: _currentStage == _Stage.package ||
                _currentStage == _Stage.payment),
        _StageItem(
          label: 'Parcel',
          icon: Icons.inventory_2_outlined,
          active: _currentStage == _Stage.package,
          done: _currentStage == _Stage.payment,
        ),
        _StageConnector(done: _currentStage == _Stage.payment),
        _StageItem(
          label: 'Confirm',
          icon: Icons.payments_outlined,
          active: _currentStage == _Stage.payment,
          done: false,
        ),
      ],
    );
  }

  Widget _buildSectionHeader(
    String title,
    VoidCallback onBack, {
    Widget? trailing,
  }) {
    return Row(
      children: [
        IconButton(
          onPressed: onBack,
          icon: const Icon(Icons.arrow_back),
          splashRadius: 20,
        ),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        if (trailing != null) ...[
          const Spacer(),
          trailing,
        ],
      ],
    );
  }

  Widget _buildLocationField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    required Color iconColor,
    Widget? suffix,
    ValueChanged<String>? onChanged,
    FocusNode? focusNode,
    TextInputAction? textInputAction,
    ValueChanged<String>? onFieldSubmitted,
  }) {
    final hasFocus = focusNode?.hasFocus ?? false;
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.primarySoft.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: hasFocus
              ? AppTheme.primary.withValues(alpha: 0.3)
              : Colors.transparent,
          width: 1.5,
        ),
      ),
      child: TextFormField(
        focusNode: focusNode,
        controller: controller,
        textInputAction: textInputAction,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(
            color: hasFocus ? AppTheme.primary : AppTheme.muted,
            fontWeight: FontWeight.w500,
            fontSize: 14,
          ),
          hintText: hint,
          hintStyle: const TextStyle(color: AppTheme.muted, fontSize: 14),
          prefixIcon: Icon(icon,
              color: hasFocus ? AppTheme.primary : iconColor, size: 20),
          suffixIcon: suffix,
          border: InputBorder.none,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          floatingLabelBehavior: FloatingLabelBehavior.auto,
        ),
        onChanged: onChanged,
        onFieldSubmitted: onFieldSubmitted,
        validator: (value) {
          if (value == null || value.trim().isEmpty) {
            return 'Required';
          }
          return null;
        },
      ),
    );
  }

  bool get _locationsReady =>
      _pickup != null &&
      _dest != null &&
      _pickup!.length >= 2 &&
      _dest!.length >= 2;

  bool get _isLocationFieldFocused =>
      _pickupFocus.hasFocus || _destFocus.hasFocus;

  bool get _packageStageComplete =>
      _packageDescCtrl.text.trim().isNotEmpty &&
      _recipientNameCtrl.text.trim().isNotEmpty &&
      _recipientPhoneCtrl.text.trim().isNotEmpty;

  Widget _buildLocationInputs(BuildContext context) {
    final roundTripButton = Tooltip(
      message: _roundTrip ? 'Round trip enabled' : 'Enable round trip',
      child: Ink(
        decoration: BoxDecoration(
          color: _roundTrip ? AppTheme.accent : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: _roundTrip ? AppTheme.accent : AppTheme.primarySoft,
          ),
        ),
        child: IconButton(
          onPressed: () {
            setState(() {
              _roundTrip = !_roundTrip;
            });
          },
          icon: Icon(
            Icons.loop,
            color: _roundTrip ? AppTheme.text : Colors.black54,
            size: 20,
          ),
          tooltip: 'Toggle round trip',
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildLocationField(
          controller: _pickupCtrl,
          focusNode: _pickupFocus,
          label: 'Pickup location',
          hint: 'Where are you?',
          icon: Icons.radio_button_checked,
          iconColor: AppTheme.primary,
          textInputAction: TextInputAction.next,
          suffix: _isSearchingPickup
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: Padding(
                      padding: EdgeInsets.all(12),
                      child: CircularProgressIndicator(strokeWidth: 2)))
              : IconButton(
                  tooltip: 'Use current location',
                  icon: const Icon(Icons.my_location, size: 20),
                  onPressed: _useCurrentLocation,
                ),
          onFieldSubmitted: (_) => _destFocus.requestFocus(),
          onChanged: (value) {
            setState(() {
              _pickup = null;
              _driverCoordinates = const [];
              _nearbyDrivers = const [];
            });
            _stopDriverLocationPolling();
            if (mounted) {
              setState(() => _driverMarkers = const <Marker>{});
            }
            _clearRouteOverlays();
            _onPickupChanged(value);
          },
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _buildLocationField(
                controller: _destCtrl,
                focusNode: _destFocus,
                label: 'Where to?',
                hint: 'Enter destination',
                icon: Icons.location_on_outlined,
                iconColor: AppTheme.primary,
                textInputAction: TextInputAction.done,
                suffix: _isSearchingDest
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: Padding(
                            padding: EdgeInsets.all(12),
                            child: CircularProgressIndicator(strokeWidth: 2)))
                    : IconButton(
                        tooltip: 'Saved places',
                        icon: const Icon(Icons.bookmark_border),
                        onPressed: _showSavedLocations,
                      ),
                onFieldSubmitted: (_) =>
                    unawaited(_handleDestinationSubmitted()),
                onChanged: (value) {
                  setState(() {
                    _dest = null;
                  });
                  _clearRouteOverlays();
                  _onDestinationChanged(value);
                },
              ),
            ),
            roundTripButton,
          ],
        ),
        if (_pickupSuggestions.isNotEmpty)
          _SuggestionList(
            suggestions: _pickupSuggestions,
            onSuggestionSelected: _selectPickup,
          ),
        if (_destSuggestions.isNotEmpty)
          _SuggestionList(
            suggestions: _destSuggestions,
            onSuggestionSelected: (suggestion) async {
              await _selectDestination(suggestion);
            },
          ),
      ],
    );
  }

  void _scheduleSearchCardHeightMeasurement() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final context = _searchCardKey.currentContext;
      if (context == null) return;
      final newHeight = context.size?.height ?? 0;
      if ((newHeight - _searchCardHeight).abs() > 0.5) {
        setState(() {
          _searchCardHeight = newHeight;
        });
      }
    });
  }

  void _updateMapSize(ui.Size size) {
    if (!size.width.isFinite ||
        !size.height.isFinite ||
        size.width <= 0 ||
        size.height <= 0) {
      return;
    }
    if (_mapSize == size) {
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _mapSize = size;
      _pinScreenCoordinate ??= ScreenCoordinate(
        x: (size.width / 2).round(),
        y: (size.height / 2).round(),
      );
    });
  }

  void _retainLocationFocus() {
    if (_lastFocusedPickup) {
      _pickupFocus.requestFocus();
    } else {
      _destFocus.requestFocus();
    }
    _selectingLocation = true;
  }

  void _cancelMapSelection() {
    setState(() {
      _selectingLocation = false;
    });
  }

  Future<void> _confirmMapSelection() async {
    final target = _lastCameraTarget;
    if (target == null) return;

    // Immediately cancel any pending idle geocoding to prevent race conditions
    _mapIdleDebounce?.cancel();

    // Ensure we unmask the selection before geocoding starts
    final screen = _centerScreenCoordinate();

    // Await the application of the selected location
    await _applyLocationFromMapSelection(target, screen);

    if (mounted) {
      setState(() => _selectingLocation = false);
      // Unfocus inputs before advancing to prevent focus-related re-geocoding
      FocusScope.of(context).unfocus();
      _maybeAdvanceStageToPackage();
    }
  }

  ScreenCoordinate _centerScreenCoordinate() {
    final size = _mapSize;
    if (size == null) {
      return const ScreenCoordinate(x: 0, y: 0);
    }
    return ScreenCoordinate(
      x: (size.width / 2).round(),
      y: (size.height / 2).round(),
    );
  }

  Widget _buildPaymentSection() {
    const categories = ['card', 'pos'];
    const tabTitles = ['Card', 'POS'];
    final effectiveMethods = _paymentMethods.isNotEmpty
        ? _paymentMethods
        : [_buildPaystackDefault()];
    final grouped = <String, List<Map<String, String>>>{};
    for (final method in effectiveMethods) {
      final type = method['type'] ?? 'card';
      final normalized = _normalizePaymentCategory(type);
      if (normalized == 'bank' || normalized == 'cash') continue;
      grouped.putIfAbsent(normalized, () => []).add(method);
    }
    grouped['pos'] = [
      {
        'id': 'cash_atm',
        'label': 'ATM Card',
        'type': 'cash',
      },
      {
        'id': 'cash_transfer',
        'label': 'Transfer',
        'type': 'cash',
      },
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader('Payment method', _backToPackageStage),
        const SizedBox(height: 12),
        DefaultTabController(
          length: categories.length,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TabBar(
                labelColor: AppTheme.primary,
                unselectedLabelColor: AppTheme.muted,
                indicatorColor: AppTheme.primary,
                tabs: tabTitles.map((title) => Tab(text: title)).toList(),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 96,
                child: TabBarView(
                  children: categories
                      .map((category) => _buildPaymentOptionsContent(
                            grouped[category] ?? const [],
                            category,
                          ))
                      .toList(),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: _canRequestDelivery ? _openRideSelection : null,
            style: ElevatedButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
            ),
            child: _isRequesting
                ? const SizedBox(
                    height: 22,
                    width: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppTheme.surface,
                    ),
                  )
                : const Text('Find rider'),
          ),
        ),
      ],
    );
  }

  Widget _buildPaymentOptionsContent(
    List<Map<String, String>> methods,
    String category,
  ) {
    if (methods.isEmpty) {
      final label = category == 'pos' ? 'POS' : category;
      return Center(
        child: Text(
          'No saved $label methods.',
          style: const TextStyle(color: AppTheme.muted),
        ),
      );
    }
    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        children: methods.map(_buildPaymentOption).toList(),
      ),
    );
  }

  String _normalizePaymentCategory(String input) {
    final lower = input.toLowerCase();
    if (lower.contains('cash')) return 'cash';
    if (lower.contains('bank')) return 'bank';
    if (lower.contains('pos')) return 'pos';
    return 'card';
  }

  Widget _buildPaymentOption(Map<String, String> method) {
    final id = method['id'] ?? '';
    final label = method['label'] ?? method['title'] ?? 'Payment method';
    final selected = _selectedPaymentId == id;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => setState(() => _selectedPaymentId = id),
      selectedColor: AppTheme.accent,
      labelStyle: TextStyle(
        color: selected ? AppTheme.text : AppTheme.text,
      ),
    );
  }

  Map<String, String> _buildPaystackDefault() {
    return {
      'id': _paystackOpenChannelId,
      'label': 'Pay with Paystack',
      'type': 'card',
    };
  }

  List<Map<String, String>> _withPaystackFallback(
    List<Map<String, String>> methods,
  ) {
    final filtered = methods
        .where((method) => method['id'] != _paystackOpenChannelId)
        .toList();
    return [_buildPaystackDefault(), ...filtered];
  }

  bool get _canRequestDelivery =>
      _packageStageComplete && _selectedPaymentId != null;

  Future<void> _loadPaymentMethods() async {
    final auth = context.read<AuthStore>();
    final token = auth.token;
    if (token == null) return;
    final api = ApiClient(baseUrl: apiBase, authToken: token);
    try {
      final res = await api.get('/passenger/payments');
      final methods = <Map<String, String>>[];
      final responseMap = safeMap(res);
      final rawMethods =
          (responseMap['methods'] ?? responseMap['payments']) as List<dynamic>?;
      if (rawMethods is List) {
        for (final item in rawMethods) {
          final method = safeMap(item);
          final id = (method['id'] ?? method['code'] ?? method['slug'] ?? '')
              .toString();
          final title = (method['title'] ??
                  method['label'] ??
                  method['name'] ??
                  'Payment method')
              .toString();
          final typeValue = (method['type'] ?? method['category'] ?? 'card')
              .toString()
              .toLowerCase();
          final normalizedType = _normalizePaymentCategory(typeValue);
          if (normalizedType == 'bank' || normalizedType == 'cash') continue;
          methods.add({'id': id, 'label': title, 'type': normalizedType});
        }
      }
      if (!mounted) return;
      setState(() {
        _paymentMethods = _withPaystackFallback(methods);
        if (_paymentMethods.isNotEmpty && _selectedPaymentId == null) {
          _selectedPaymentId = _paymentMethods.first['id'];
        }
      });
    } catch (_) {
      // ignore
    }
  }

  Widget _buildDetailField({
    required TextEditingController controller,
    required String label,
    String? hint,
    IconData? icon,
    TextInputType keyboardType = TextInputType.text,
    int maxLines = 1,
    String? Function(String?)? validator,
    TextInputAction? textInputAction,
    ValueChanged<String>? onChanged,
    ValueChanged<String>? onFieldSubmitted,
    Widget? suffix,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.primarySoft.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
      ),
      child: TextFormField(
        controller: controller,
        keyboardType: keyboardType,
        maxLines: maxLines,
        textInputAction: textInputAction,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(
              color: AppTheme.muted, fontSize: 13, fontWeight: FontWeight.w500),
          hintText: hint,
          hintStyle: const TextStyle(color: AppTheme.muted, fontSize: 13),
          prefixIcon: icon != null
              ? Icon(icon, color: AppTheme.primary, size: 18)
              : null,
          suffixIcon: suffix,
          border: InputBorder.none,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
        onChanged: onChanged,
        onFieldSubmitted: onFieldSubmitted,
        validator: validator ??
            (value) {
              if (value == null || value.trim().isEmpty) {
                return 'Required';
              }
              return null;
            },
      ),
    );
  }
}

// =====================
// Helper UI widgets
// =====================

class _SuggestionList extends StatelessWidget {
  const _SuggestionList({
    required this.suggestions,
    required this.onSuggestionSelected,
  });

  final List<PlaceSuggestion> suggestions;
  final ValueChanged<PlaceSuggestion> onSuggestionSelected;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: ListView.separated(
          separatorBuilder: (_, __) =>
              Divider(height: 1, color: AppTheme.border.withValues(alpha: 0.5)),
          shrinkWrap: true,
          physics: const ClampingScrollPhysics(),
          itemCount: suggestions.length,
          itemBuilder: (context, index) {
            final suggestion = suggestions[index];
            return ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.primarySoft,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.location_on_rounded,
                    size: 18, color: AppTheme.primary),
              ),
              title: Text(
                suggestion.label,
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
              subtitle: Text(
                suggestion.placeName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12),
              ),
              onTap: () => onSuggestionSelected(suggestion),
            );
          },
        ),
      ),
    );
  }
}

class _StageItem extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool active;
  final bool done;

  const _StageItem({
    required this.label,
    required this.icon,
    required this.active,
    required this.done,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: active
                ? AppTheme.primary
                : (done
                    ? AppTheme.secondary.withValues(alpha: 0.1)
                    : Colors.transparent),
            shape: BoxShape.circle,
            border: Border.all(
              color: done
                  ? AppTheme.secondary
                  : (active ? AppTheme.primary : AppTheme.border),
              width: 1.5,
            ),
          ),
          child: Icon(
            done ? Icons.check : icon,
            size: 16,
            color: active
                ? Colors.white
                : (done ? AppTheme.secondary : AppTheme.muted),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: active ? FontWeight.w800 : FontWeight.w600,
            color: active ? AppTheme.text : AppTheme.muted,
          ),
        ),
      ],
    );
  }
}

class _StageConnector extends StatelessWidget {
  final bool done;
  const _StageConnector({required this.done});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: Container(
          height: 2,
          color: done ? AppTheme.secondary : AppTheme.border,
        ),
      ),
    );
  }
}

class _PromoBadge extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.secondary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.stars, color: AppTheme.secondary, size: 14),
          SizedBox(width: 6),
          Text(
            '15% OFF NEW DELIVERY',
            style: TextStyle(
              color: AppTheme.secondary,
              fontWeight: FontWeight.w800,
              fontSize: 10,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _WebMapGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = const Color(0xFFD4DDD6)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;

    final roadPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = 6
      ..style = PaintingStyle.stroke;

    // Background road lines
    const spacing = 60.0;
    for (double x = 0; x < size.width + spacing; x += spacing) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), linePaint);
    }
    for (double y = 0; y < size.height + spacing; y += spacing) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
    }

    // Main avenues
    final path = Path()
      ..moveTo(0, size.height * 0.4)
      ..cubicTo(
        size.width * 0.3,
        size.height * 0.35,
        size.width * 0.7,
        size.height * 0.55,
        size.width,
        size.height * 0.5,
      );
    canvas.drawPath(path, roadPaint);

    final path2 = Path()
      ..moveTo(size.width * 0.5, 0)
      ..cubicTo(
        size.width * 0.45,
        size.height * 0.4,
        size.width * 0.55,
        size.height * 0.6,
        size.width * 0.4,
        size.height,
      );
    canvas.drawPath(path2, roadPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
