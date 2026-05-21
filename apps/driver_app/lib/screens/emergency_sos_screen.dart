import 'package:flutter/material.dart';
import 'package:core/ui_primitives.dart';

class DriverEmergencySosScreen extends StatelessWidget {
  const DriverEmergencySosScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      appBar: AppBar(title: const Text('Emergency SOS')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Emergency Activated',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
            ),
            const SizedBox(height: 8),
            const Text(
              'Your location is being shared with emergency contacts and local authorities.',
            ),
            const SizedBox(height: 12),
            const Text('Status: Active'),
            const Text('Location Shared: âœ“ Yes'),
            const Text('Emergency Contacts: 3 Notified'),
            const Spacer(),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {},
                    child: const Text('Call Emergency Services'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
