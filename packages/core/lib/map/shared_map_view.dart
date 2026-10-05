import 'package:flutter/foundation.dart' show kDebugMode, kIsWeb;
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../config.dart';

class SharedMapView extends StatefulWidget {
  const SharedMapView({
    super.key,
    required this.center,
    this.zoom = 14.0,
    this.showUserPuck = true,
    this.onMapReady,
    this.markers = const <Marker>{},
    this.polylines = const <Polyline>{},
  });

  final LatLng center;
  final double zoom;
  final bool showUserPuck;
  final void Function(GoogleMapController map)? onMapReady;
  final Set<Marker> markers;
  final Set<Polyline> polylines;

  @override
  State<SharedMapView> createState() => _SharedMapViewState();
}

class _SharedMapViewState extends State<SharedMapView> {
  @override
  Widget build(BuildContext context) {
    if (kIsWeb && CoreConfig.googleMapsApiKey.isEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Container(
          height: 240,
          color: const Color(0xFFF8FAFC),
          alignment: Alignment.center,
          padding: const EdgeInsets.all(20),
          child: const Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.map_outlined, size: 40, color: Color(0xFF94A3B8)),
              SizedBox(height: 12),
              Text(
                kDebugMode
                    ? 'Google Maps API key is missing.'
                    : 'Map unavailable',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF334155),
                ),
              ),
              SizedBox(height: 6),
              Text(
                kDebugMode
                    ? 'Set GOOGLE_MAPS_API_KEY in local.properties, environment variables, or your web env.js.'
                    : 'We can\'t show the map right now. Addresses and delivery details are still shown below.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: Color(0xFF64748B),
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: 240,
        child: GoogleMap(
          initialCameraPosition: CameraPosition(
            target: widget.center,
            zoom: widget.zoom,
          ),
          myLocationEnabled: widget.showUserPuck,
          myLocationButtonEnabled: false,
          compassEnabled: true,
          zoomControlsEnabled: false,
          markers: widget.markers,
          polylines: widget.polylines,
          onMapCreated: (controller) {
            widget.onMapReady?.call(controller);
          },
        ),
      ),
    );
  }
}
