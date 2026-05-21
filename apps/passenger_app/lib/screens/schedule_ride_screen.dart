import 'package:flutter/material.dart';
import 'package:core/ui_primitives.dart';

class ScheduleRideScreen extends StatelessWidget{
  const ScheduleRideScreen({super.key});
  @override
  Widget build(BuildContext context){
    final times = ['12:00 AM','12:30 AM','01:00 AM','01:30 AM','02:00 AM','02:30 AM','03:00 AM','03:30 AM','04:00 AM','04:30 AM','05:00 AM','05:30 AM','06:00 AM','06:30 AM','07:00 AM','07:30 AM','08:00 AM','08:30 AM','09:00 AM','09:30 AM','10:00 AM'];
    return ResponsiveScaffold(
      appBar: AppBar(title: const Text('Schedule a Delivery')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SurfaceCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  decoration: const InputDecoration(
                    labelText: 'Pickup location',
                    hintText: 'Where from?',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  decoration: const InputDecoration(
                    labelText: 'Delivery destination',
                    hintText: 'Where to send it?',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  decoration: const InputDecoration(
                    labelText: 'Select Date',
                    hintText: 'Pick a date',
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Select Delivery Time',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: times
                      .map((t) => ChoiceChip(
                            label: Text(t),
                            selected: t == '12:00 AM',
                          ))
                      .toList(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: () => Navigator.pushNamed(context, '/ride-select'),
            child: const Text('Continue to Delivery Selection'),
          ),
        ],
      ),
    );
  }
}
