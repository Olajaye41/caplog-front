import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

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
