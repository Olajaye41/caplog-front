import 'package:core/auth_store.dart';
import 'package:core/theme.dart';
import 'package:core/utils/safe_map.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/ui_primitives.dart';

class VehicleInformationScreen extends StatelessWidget {
  const VehicleInformationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthStore>();
    final user = auth.user ?? {};
    final driver = safeMap(user['driver']);
    final vehicles = (driver['vehicles'] as List?) ?? const [];
    final vehicle =
        vehicles.isNotEmpty ? safeMap(vehicles.first) : <String, dynamic>{};

    final details = {
      'Brand / Make': vehicle['make']?.toString(),
      'Model': vehicle['model']?.toString(),
      'Year': vehicle['year']?.toString(),
      'Color': vehicle['color']?.toString(),
      'Plate number': vehicle['plate_number']?.toString(),
      'Registration number': vehicle['registration_number']?.toString(),
      'Engine capacity (cc)': vehicle['engine_capacity']?.toString(),
    };

    return ResponsiveScaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
          children: [
            _Header(onBack: () => Navigator.pop(context)),
            const SizedBox(height: 24),
            if (vehicle.isEmpty)
              _EmptyState(
                onAdd: () => Navigator.pushNamed(
                  context,
                  '/onboarding/motorcycle',
                ),
              )
            else
              _InfoCard(
                title: 'Bike details',
                items: details,
              ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppTheme.primary, AppTheme.secondary],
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
                color: AppTheme.surface,
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Bike information',
            style: TextStyle(
              color: AppTheme.surface,
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'These details match your onboarding profile.',
            style: TextStyle(color: Color(0xFFE3F4EA)),
          ),
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.title, required this.items});

  final String title;
  final Map<String, String?> items;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          const SizedBox(height: 12),
          ...items.entries.map(
            (entry) => _InfoRow(
              label: entry.key,
              value: entry.value?.isNotEmpty == true ? entry.value! : 'Not set',
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: AppTheme.muted,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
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
    return SurfaceCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'No bike details saved yet.',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          const SizedBox(height: 8),
          const Text(
            'Complete your bike onboarding to add your details here.',
            style: TextStyle(color: AppTheme.muted),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: onAdd,
            child: const Text('Add bike details'),
          ),
        ],
      ),
    );
  }
}
