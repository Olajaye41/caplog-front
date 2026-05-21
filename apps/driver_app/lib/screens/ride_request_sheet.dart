import 'package:flutter/material.dart';
import 'package:core/theme.dart';

class RideRequestSheet extends StatelessWidget {
  const RideRequestSheet({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Picking up passenger',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
            ),
            const SizedBox(height: 8),
            const Text(
              'Victoria Island, Lagos',
              style: TextStyle(color: AppTheme.muted),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: const [
                Text('Sarah K. - 4.8 rating - 127 trips'),
                Text(
                  'Trip Code: 7384',
                  style: TextStyle(color: AppTheme.muted),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Destination -> Lekki Phase 1',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Row(
              children: const [
                Expanded(child: Text('Trip Distance 6.8 km')),
                Text(
                  'Earnings NGN 2,500',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {},
                    child: const Text('Call'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {},
                    child: const Text('Message'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () {},
                    child: const Text('Arrived at Pickup'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.primary.withAlpha(15),
                borderRadius: BorderRadius.circular(AppTheme.rMd),
              ),
              child: Row(
                children: const [
                  Icon(Icons.navigation_outlined, color: AppTheme.primary),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'In 300 meters -> Turn right on Ajose Adeogun\n'
                      '0.5 km to pickup ~ 2 min',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
