import 'package:core/theme.dart';
import 'package:core/utils/route_args_reader.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:core/ui_primitives.dart';

class ShareSheetScreen extends StatefulWidget {
  const ShareSheetScreen({super.key});

  @override
  State<ShareSheetScreen> createState() => _ShareSheetScreenState();
}

class _ShareSheetScreenState extends State<ShareSheetScreen> {
  ShareTripDetails? _details;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_details != null) return;
    final args = ModalRoute.of(context)?.settings.arguments;
    _details = ShareTripDetails.fromRouteArgs(args);
  }

  @override
  Widget build(BuildContext context) {
    final details = _details;
    if (details == null) {
      return const ResponsiveScaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return ResponsiveScaffold(
      backgroundColor: Colors.black.withValues(alpha: 0.45),
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: _ShareCard(
                details: details,
                onClose: () => Navigator.maybePop(context),
                onShare: () => _share(details),
                onCopy: () => _copy(details),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _share(ShareTripDetails details) async {
    await Share.share(
      details.shareMessage,
      subject: 'Share Trip Details',
    );
  }

  Future<void> _copy(ShareTripDetails details) async {
    await Clipboard.setData(ClipboardData(text: details.shareMessage));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Trip details copied to clipboard')),
    );
  }
}

class _ShareCard extends StatelessWidget {
  const _ShareCard({
    required this.details,
    required this.onClose,
    required this.onShare,
    required this.onCopy,
  });

  final ShareTripDetails details;
  final VoidCallback onClose;
  final VoidCallback onShare;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final fields = details.fields;
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(32),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 32,
            offset: Offset(0, 18),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Share Trip Details',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                onPressed: onClose,
                style: IconButton.styleFrom(
                  backgroundColor: AppTheme.primarySoft,
                ),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            decoration: BoxDecoration(
              color: AppTheme.primarySoft,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final field in fields) ...[
                  _ShareField(label: field.key, value: field.value),
                  if (!identical(field, fields.last))
                    const Divider(
                      height: 18,
                      thickness: 0.6,
                      color: AppTheme.primarySoft,
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: onShare,
              child: const Text('Share Trip Details'),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onCopy,
              icon: const Icon(Icons.copy_rounded, color: AppTheme.text),
              label: const Text('Copy to Clipboard'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                side: const BorderSide(color: Color(0xFFE2E8F0)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.rLg),
                ),
                foregroundColor: AppTheme.text,
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Share your trip details with friends and family for safety',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.muted),
          ),
        ],
      ),
    );
  }
}

class _ShareField extends StatelessWidget {
  const _ShareField({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: AppTheme.muted,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          value,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}

class ShareTripDetails {
  ShareTripDetails({
    required this.driverName,
    required this.vehicleLabel,
    required this.plateNumber,
    required this.tripCode,
    required this.etaLabel,
  });

  factory ShareTripDetails.fromRouteArgs(dynamic raw) {
    final reader = RouteArgsReader(raw);
    final driver = reader.string([
          'driverName',
          'driver_name',
          'driver.full_name',
          'driver.name',
          'ride.driver.name'
        ]) ??
        'Assigned rider';

    final vehicleName = reader.string([
          'vehicle_name',
          'vehicle',
          'vehicle.model',
          'vehicleModel',
          'ride.vehicle.model',
          'car_model',
        ]) ??
        '';
    final vehicleMake = reader.string([
          'vehicle_make',
          'vehicle.make',
          'vehicleMake',
          'ride.vehicle.make',
          'car_make',
        ]) ??
        '';
    final vehicleCombined = _combineVehicle(vehicleMake, vehicleName);

    final plate = reader.string([
          'plate_number',
          'plateNumber',
          'vehicle.plate',
          'vehicle.plate_number',
          'license_plate',
          'ride.vehicle.plate_number',
        ]) ??
        '—';

    final tripCode = reader.string([
          'trip_code',
          'tripCode',
          'ride_code',
          'share_code',
          'confirmation_code',
          'ride.reference',
        ]) ??
        '#0000';

    final etaMinutes =
        reader.number(['eta_minutes', 'etaMinutes', 'eta_min']) ??
            reader.number(['ride.eta_minutes', 'driver.eta_minutes']);
    final etaString =
        reader.string(['eta', 'eta_text', 'arrival_text', 'ride.eta_text']) ??
            _formatEta(etaMinutes);

    return ShareTripDetails(
      driverName: driver,
      vehicleLabel:
          vehicleCombined.isNotEmpty ? vehicleCombined : 'Vehicle assigned',
      plateNumber: plate,
      tripCode: tripCode,
      etaLabel: etaString ?? 'Calculating...',
    );
  }

  final String driverName;
  final String vehicleLabel;
  final String plateNumber;
  final String tripCode;
  final String etaLabel;

  List<MapEntry<String, String>> get fields => [
        MapEntry('Driver', driverName),
        MapEntry('Vehicle', vehicleLabel),
        MapEntry('Plate Number', plateNumber),
        MapEntry('Trip Code', tripCode),
        MapEntry('ETA', etaLabel),
      ];

  String get shareMessage {
    final buffer = StringBuffer('Trip Details\n');
    for (final field in fields) {
      buffer.writeln('${field.key}: ${field.value}');
    }
    return buffer.toString().trim();
  }

  static String? _formatEta(double? minutes) {
    if (minutes == null) return null;
    if (minutes < 1) return 'Arriving now';
    if (minutes.round() == 1) return '1 min';
    return '${minutes.round()} min';
  }

  static String _combineVehicle(String make, String model) {
    final values =
        [make, model].where((value) => value.trim().isNotEmpty).toList();
    if (values.isEmpty) return '';
    if (values.length == 1) return values.first;
    return '${values.first} ${values.last}';
  }
}



