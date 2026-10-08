import 'dart:convert';

import 'package:core/config.dart';
import 'package:core/services/places_service.dart';
import 'package:core/theme.dart';
import 'package:core/user_message.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:core/ui_primitives.dart';

class SavedPlacesScreen extends StatefulWidget {
  const SavedPlacesScreen({super.key});

  @override
  State<SavedPlacesScreen> createState() => _SavedPlacesScreenState();
}

class _SavedPlacesScreenState extends State<SavedPlacesScreen> {
  static const _prefsKey = 'saved_places';
  final _placesService = PlacesService(CoreConfig.googleMapsApiKey);
  List<SavedPlace> _places = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadPlaces();
  }

  Future<void> _loadPlaces() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) {
        setState(() {
          _places = const [];
          _loading = false;
        });
        return;
      }
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final items = decoded
            .whereType<Map>()
            .map((e) => SavedPlace.fromJson(Map<String, dynamic>.from(e)))
            .toList();
        setState(() {
          _places = items;
          _loading = false;
        });
        return;
      }
      setState(() => _loading = false);
    } catch (e) {
      setState(() {
        _error = userMessage(e, fallback: 'Unable to load saved places right now.');
        _loading = false;
      });
    }
  }

  Future<void> _savePlaces() async {
    final prefs = await SharedPreferences.getInstance();
    final payload = jsonEncode(_places.map((e) => e.toJson()).toList());
    await prefs.setString(_prefsKey, payload);
  }

  Future<void> _addPlace(SavedPlace place) async {
    setState(() {
      _places = [place, ..._places];
    });
    await _savePlaces();
  }

  Future<void> _deletePlace(SavedPlace place) async {
    setState(() {
      _places = _places.where((p) => p.id != place.id).toList();
    });
    await _savePlaces();
  }

  Future<void> _openAddOptions() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _AddPlaceSheet(
        placesService: _placesService,
        onSaved: (place) => _addPlace(place),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadPlaces,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
            children: [
              _Header(
                onBack: () => Navigator.pop(context),
                onAdd: _openAddOptions,
              ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(
                  _error!,
                  style: const TextStyle(color: Colors.redAccent),
                ),
              ],
              const SizedBox(height: 20),
              if (_loading)
                const Center(child: CircularProgressIndicator())
              else if (_places.isEmpty)
                _EmptyState(onAdd: _openAddOptions)
              else
                ..._places.map(
                  (place) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _PlaceCard(
                      place: place,
                      onDelete: () => _deletePlace(place),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onBack, required this.onAdd});

  final VoidCallback onBack;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppTheme.primary, AppTheme.primary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 18,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                onPressed: onBack,
                icon: const Icon(Icons.arrow_back_ios_new),
                color: Colors.white,
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: onAdd,
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                icon: const Icon(Icons.add),
                label: const Text('Add place'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Saved places',
            style: TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Store frequent stops for faster requests.',
            style: TextStyle(color: Colors.white70),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        boxShadow: const [
          BoxShadow(
            color: Color(0x08000000),
            blurRadius: 16,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'No saved places yet.',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          const SizedBox(height: 8),
          const Text(
            'Add home, work, or frequent destinations.',
            style: TextStyle(color: AppTheme.muted),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: onAdd,
            child: const Text('Add a place'),
          ),
        ],
      ),
    );
  }
}

class _PlaceCard extends StatelessWidget {
  const _PlaceCard({required this.place, required this.onDelete});

  final SavedPlace place;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        boxShadow: const [
          BoxShadow(
            color: Color(0x08000000),
            blurRadius: 16,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(place.icon, color: AppTheme.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  place.label,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  place.address,
                  style: const TextStyle(color: AppTheme.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline),
            color: Colors.redAccent,
          ),
        ],
      ),
    );
  }
}

class _AddPlaceSheet extends StatefulWidget {
  const _AddPlaceSheet({
    required this.placesService,
    required this.onSaved,
  });

  final PlacesService placesService;
  final ValueChanged<SavedPlace> onSaved;

  @override
  State<_AddPlaceSheet> createState() => _AddPlaceSheetState();
}

class _AddPlaceSheetState extends State<_AddPlaceSheet> {
  int _tabIndex = 0;
  final _searchCtrl = TextEditingController();
  List<PlaceSuggestion> _suggestions = const [];
  bool _searching = false;
  String? _searchError;
  int _searchToken = 0;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _search(String query) async {
    final token = ++_searchToken;
    if (query.trim().isEmpty) {
      setState(() {
        _suggestions = const [];
        _searchError = null;
      });
      return;
    }
    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      final results = await widget.placesService.search(query);
      if (!mounted || token != _searchToken) return;
      setState(() {
        _suggestions = results;
        _searching = false;
      });
    } catch (e) {
      if (!mounted || token != _searchToken) return;
      setState(() {
        _searchError = userMessage(e, fallback: 'Unable to search places right now.');
        _searching = false;
      });
    }
  }

  Future<void> _saveFromSuggestion(PlaceSuggestion suggestion) async {
    final label = await _askForLabel(suggestion.label);
    if (label == null || label.isEmpty) return;
    final place = SavedPlace(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      label: label,
      address: suggestion.placeName,
      latitude: suggestion.latitude,
      longitude: suggestion.longitude,
    );
    widget.onSaved(place);
    if (mounted) Navigator.pop(context);
  }

  Future<String?> _askForLabel(String initial) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('Name this place'),
          content: TextField(
            controller: controller,
            decoration: const InputDecoration(hintText: 'Home, Work, Gym...'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, controller.text.trim()),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    return result;
  }

  @override
  Widget build(BuildContext context) {
    return SheetSurface(
      padding: EdgeInsets.fromLTRB(
        20,
        8,
        20,
        24 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Add a place',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _TabChip(
                label: 'Search',
                selected: _tabIndex == 0,
                onTap: () => setState(() => _tabIndex = 0),
              ),
              const SizedBox(width: 8),
              _TabChip(
                label: 'Pin drop',
                selected: _tabIndex == 1,
                onTap: () => setState(() => _tabIndex = 1),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_tabIndex == 0) ...[
            TextField(
              controller: _searchCtrl,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search for a place',
              ),
              onChanged: _search,
            ),
            const SizedBox(height: 12),
            if (_searching)
              const Center(child: CircularProgressIndicator())
            else if (_searchError != null)
              Text(
                _searchError!,
                style: const TextStyle(color: Colors.redAccent),
              )
            else if (_suggestions.isEmpty)
              const Text(
                'Search for your home, work, or favorite spots.',
                style: TextStyle(color: AppTheme.muted),
              )
            else
              ..._suggestions.map(
                (suggestion) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.place_outlined),
                  title: Text(suggestion.label),
                  subtitle: Text(suggestion.placeName),
                  onTap: () => _saveFromSuggestion(suggestion),
                ),
              ),
          ] else
            _PinDropPicker(
              placesService: widget.placesService,
              onSaved: (place) {
                widget.onSaved(place);
                Navigator.pop(context);
              },
            ),
        ],
      ),
    );
  }
}

class _TabChip extends StatelessWidget {
  const _TabChip({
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

class _PinDropPicker extends StatefulWidget {
  const _PinDropPicker({
    required this.placesService,
    required this.onSaved,
  });

  final PlacesService placesService;
  final ValueChanged<SavedPlace> onSaved;

  @override
  State<_PinDropPicker> createState() => _PinDropPickerState();
}

class _PinDropPickerState extends State<_PinDropPicker> {
  Marker? _pinMarker;
  String? _address;
  double? _lat;
  double? _lng;
  bool _resolving = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: SizedBox(
            height: 260,
            child: GoogleMap(
              initialCameraPosition: const CameraPosition(
                target: LatLng(6.4281, 3.4219),
                zoom: 12,
              ),
              myLocationButtonEnabled: false,
              zoomControlsEnabled: false,
              markers:
                  _pinMarker != null ? {_pinMarker!} : const <Marker>{},
              onMapCreated: (_) {},
              onTap: _handleTap,
            ),


          ),
        ),
        const SizedBox(height: 12),
        if (_resolving)
          const LinearProgressIndicator(minHeight: 2)
        else
          Text(
            _address ?? 'Tap on the map to drop a pin.',
            style: const TextStyle(color: AppTheme.muted),
            textAlign: TextAlign.center,
          ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: (_lat == null || _lng == null || _address == null)
              ? null
              : () async {
                  final label = await _askForLabel(_address!);
                  if (label == null || label.isEmpty) return;
                  widget.onSaved(
                    SavedPlace(
                      id: DateTime.now().millisecondsSinceEpoch.toString(),
                      label: label,
                      address: _address!,
                      latitude: _lat!,
                      longitude: _lng!,
                    ),
                  );
                },
          child: const Text('Save this place'),
        ),
      ],
    );
  }

  Future<void> _handleTap(LatLng point) async {
  final lng = point.longitude;
  final lat = point.latitude;

  setState(() {
    _lat = lat;
    _lng = lng;
    _address = null;
    _resolving = true;
  });

  await _updatePin(lng, lat);

  final suggestion =
      await widget.placesService.reverseGeocode(lng, lat, limit: 1);

  if (!mounted) return;

  setState(() {
    _address = suggestion?.placeName ?? 'Pinned location';
    _resolving = false;
  });
}

  Future<void> _updatePin(double lng, double lat) async {
    final marker = Marker(
      markerId: const MarkerId('pin'),
      position: LatLng(lat, lng),
    );
    if (!mounted) return;
    setState(() {
      _pinMarker = marker;
    });
  }

  Future<String?> _askForLabel(String initial) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('Name this place'),
          content: TextField(
            controller: controller,
            decoration: const InputDecoration(hintText: 'Home, Work, Gym...'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, controller.text.trim()),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    return result;
  }
}

class SavedPlace {
  SavedPlace({
    required this.id,
    required this.label,
    required this.address,
    required this.latitude,
    required this.longitude,
  });

  final String id;
  final String label;
  final String address;
  final double latitude;
  final double longitude;

  IconData get icon {
    final lower = label.toLowerCase();
    if (lower.contains('home')) return Icons.home_rounded;
    if (lower.contains('work') || lower.contains('office')) {
      return Icons.work_rounded;
    }
    if (lower.contains('school')) return Icons.school_rounded;
    return Icons.place_rounded;
  }

  factory SavedPlace.fromJson(Map<String, dynamic> json) {
    return SavedPlace(
      id: json['id']?.toString() ?? '',
      label: json['label']?.toString() ?? 'Place',
      address: json['address']?.toString() ?? '',
      latitude: (json['latitude'] as num?)?.toDouble() ?? 0,
      longitude: (json['longitude'] as num?)?.toDouble() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'address': address,
        'latitude': latitude,
        'longitude': longitude,
      };
}

