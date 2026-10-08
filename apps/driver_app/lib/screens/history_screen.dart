import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/history_provider.dart';
import 'package:core/auth_provider.dart';
import 'package:core/ui_primitives.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});
  @override
  State<HistoryScreen> createState() => _S();
}

class _S extends State<HistoryScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await HistoryProvider(context.read<AuthProvider>()).fetch(role: 'driver');
      setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final hp = HistoryProvider(context.read<AuthProvider>());
    return ResponsiveScaffold(
      appBar: AppBar(title: const Text('History')),
      body: FutureBuilder(
          future: hp.fetch(role: 'driver'),
          builder: (c, s) {
            final items = hp.rides;
            if (s.connectionState == ConnectionState.waiting && items.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }
            if (items.isEmpty) return const Center(child: Text('No deliveries yet'));
            return ListView.separated(
                itemCount: items.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final r = items[i];
                  return ListTile(
                    title: Text('Delivery #${r.id} • ${r.status} • ${r.rideType}'),
                    subtitle: Text(
                        '${r.pickupAddress ?? r.pickupLat} → ${r.dropoffAddress ?? r.dropoffLat}'),
                    trailing: Text(r.fare != null
                        ? '₦${r.fare!.toStringAsFixed(0)}'
                        : '--'),
                  );
                });
          }),
    );
  }
}
