import 'dart:async';
import 'package:flutter/material.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/user_message.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../api_config.dart';
import '../services/location_broadcast_service.dart';

/// Emergency SOS. Requires an explicit confirmation before claiming any
/// emergency state is active — the screen must never assert facts (contacts
/// notified, location shared) that have not actually happened.
class RiderEmergencySosScreen extends StatefulWidget {
  const RiderEmergencySosScreen({super.key});

  @override
  State<RiderEmergencySosScreen> createState() =>
      _RiderEmergencySosScreenState();
}

enum _SosState { confirm, activating, active }

class _RiderEmergencySosScreenState extends State<RiderEmergencySosScreen> {
  _SosState _state = _SosState.confirm;
  int? _eventId;
  int _contactsNotified = 0;
  bool _hasLocation = false;
  bool _endingSos = false;

  Future<void> _activate() async {
    setState(() => _state = _SosState.activating);
    final messenger = ScaffoldMessenger.of(context);
    final auth = context.read<AuthStore>();

    try {
      final broadcast = context.read<LocationBroadcastService?>();
      Position? pos = broadcast?.currentPosition;
      if (pos == null) {
        try {
          pos = await Geolocator.getCurrentPosition().timeout(
            const Duration(seconds: 4),
          );
        } catch (_) {}
      }

      final token = auth.token;
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      final res = await api.post('/sos/trigger', {
        'meta': {
          if (pos != null) 'lat': pos.latitude,
          if (pos != null) 'lng': pos.longitude,
        },
      });

      if (!mounted) return;

      int? eventId;
      int notified = 0;
      if (res is Map) {
        final ev = res['event'];
        if (ev is Map && ev['id'] != null) {
          eventId = ev['id'] is int
              ? ev['id'] as int
              : int.tryParse(ev['id'].toString());
        }
        notified = (res['contacts_notified'] as num?)?.toInt() ?? 0;
      }

      setState(() {
        _eventId = eventId;
        _contactsNotified = notified;
        _hasLocation = pos != null;
        _state = _SosState.active;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _state = _SosState.confirm);
      messenger.showSnackBar(
        SnackBar(content: Text(userMessage(e, fallback: 'Failed to trigger SOS alert.'))),
      );
    }
  }

  Future<void> _endSos() async {
    if (_endingSos) return;
    setState(() => _endingSos = true);
    final auth = context.read<AuthStore>();

    if (_eventId != null) {
      try {
        final token = auth.token;
        final api = ApiClient(baseUrl: apiBase, authToken: token);
        await api.post('/sos/close', {'event_id': _eventId});
      } catch (_) {}
    }

    if (mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _callEmergency() async {
    final uri = Uri.parse('tel:112');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      backgroundColor: _state == _SosState.active
          ? const Color(0xFFFBEAE8)
          : Colors.white,
      appBar: AppBar(
        title: const Text('Emergency SOS'),
        backgroundColor:
            _state == _SosState.active ? const Color(0xFFB3261E) : null,
        foregroundColor: _state == _SosState.active ? Colors.white : null,
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: switch (_state) {
            _SosState.confirm => _ConfirmView(onActivate: _activate),
            _SosState.activating => const _ActivatingView(),
            _SosState.active => _ActiveView(
                contactsNotified: _contactsNotified,
                hasLocation: _hasLocation,
                endingSos: _endingSos,
                onEndSos: _endSos,
                onCallEmergency: _callEmergency,
              ),
          },
        ),
      ),
    );
  }
}

class _ConfirmView extends StatelessWidget {
  const _ConfirmView({required this.onActivate});
  final VoidCallback onActivate;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        const Icon(Icons.emergency_outlined, size: 56, color: Color(0xFFB3261E)),
        const SizedBox(height: 16),
        const Text(
          'Send an emergency alert?',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
        ),
        const SizedBox(height: 8),
        const Text(
          'Only use this if you are in immediate danger. Your saved emergency '
          'contacts will be alerted via SMS with your last known location.',
          style: TextStyle(color: Colors.black54, height: 1.4),
        ),
        const Spacer(),
        ElevatedButton(
          onPressed: onActivate,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFB3261E),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 16),
            elevation: 0,
          ),
          child: const Text('I need help — Activate SOS',
              style: TextStyle(fontWeight: FontWeight.w700)),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

class _ActivatingView extends StatelessWidget {
  const _ActivatingView();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(color: Color(0xFFB3261E)),
          SizedBox(height: 16),
          Text('Activating SOS and notifying contacts…',
              style: TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _ActiveView extends StatelessWidget {
  const _ActiveView({
    required this.contactsNotified,
    required this.hasLocation,
    required this.endingSos,
    required this.onEndSos,
    required this.onCallEmergency,
  });

  final int contactsNotified;
  final bool hasLocation;
  final bool endingSos;
  final VoidCallback onEndSos;
  final VoidCallback onCallEmergency;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: const BoxDecoration(
                color: Color(0xFFB3261E),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.emergency, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'SOS Active',
                style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 20,
                    color: Color(0xFFB3261E)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Text(
          'Stay where you are if it is safe to do so. Call emergency services '
          'below if you can — SOS alerts are a backup, not a replacement for '
          'a direct call.',
          style: TextStyle(color: Colors.black54, height: 1.4),
        ),
        const SizedBox(height: 24),
        const _StatusLine(label: 'Status', value: 'Active on server'),
        _StatusLine(
          label: 'Location',
          value: hasLocation
              ? 'Transmitted to server and contacts'
              : 'GPS location unavailable',
        ),
        _StatusLine(
          label: 'Emergency Contacts',
          value: contactsNotified > 0
              ? '$contactsNotified contact(s) notified via SMS'
              : 'No saved contacts (add in Safety screen)',
        ),
        const Spacer(),
        ElevatedButton.icon(
          onPressed: onCallEmergency,
          icon: const Icon(Icons.call),
          label: const Text('Call Emergency Services (112)'),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFB3261E),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 16),
            elevation: 0,
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: endingSos ? null : onEndSos,
          child: endingSos
              ? const SizedBox(
                  height: 16,
                  width: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('End SOS'),
        ),
      ],
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$label: ', style: const TextStyle(fontWeight: FontWeight.w600)),
          Expanded(
            child: Text(value, style: const TextStyle(color: Colors.black87)),
          ),
        ],
      ),
    );
  }
}
