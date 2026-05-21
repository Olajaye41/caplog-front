import 'package:flutter/material.dart';
import 'package:core/ui_primitives.dart';

class PassengerSafetyScreen extends StatelessWidget {
  const PassengerSafetyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      body: Column(
        children: [
          PremiumHeader(
            title: 'Safety & Security',
            subtitle: 'Your peace of mind is our priority',
            onBack: () => Navigator.pop(context),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red.shade50,
                          foregroundColor: Colors.red.shade800,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          elevation: 0,
                        ),
                        onPressed: () {},
                        icon: const Icon(Icons.emergency),
                        label: const Text('Call 112'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.orange.shade50,
                          foregroundColor: Colors.orange.shade800,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          elevation: 0,
                        ),
                        onPressed: () {},
                        icon: const Icon(Icons.phone),
                        label: const Text('Call 767'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                const _SectionTitle(title: 'Emergency Contacts'),
                const SurfaceCard(child: _Contacts()),
                const SizedBox(height: 24),
                const _SectionTitle(title: 'Safety Settings'),
                const SurfaceCard(padding: EdgeInsets.zero, child: _Settings()),
                const SizedBox(height: 24),
                const _SectionTitle(title: 'Safety Tips'),
                SurfaceCard(
                  child: Column(
                    children: [
                      _Tip(icon: Icons.verified_user_outlined, text: 'Verify rider details before handing over items'),
                      _Tip(icon: Icons.share_location_outlined, text: 'Share active trip details with friends or family'),
                      _Tip(icon: Icons.local_police_outlined, text: 'Trust your instincts and report suspicious activity'),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  const _SectionTitle({required this.title});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 8, bottom: 12),
      child: Text(
        title.toUpperCase(),
        style: const TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 12,
          letterSpacing: 1.1,
          color: Colors.black54,
        ),
      ),
    );
  }
}

class _Tip extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Tip({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: Colors.indigo),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: const TextStyle(height: 1.4))),
        ],
      ),
    );
  }
}

class _Contacts extends StatelessWidget {
  const _Contacts();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const CircleAvatar(backgroundColor: Colors.blueGrey, child: Icon(Icons.person, color: Colors.white)),
          title: const Text('John Doe', style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: const Text('Brother - +234 803 456 7890'),
          trailing: IconButton(icon: const Icon(Icons.delete_outline, color: Colors.red), onPressed: () {}),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const CircleAvatar(backgroundColor: Colors.blueGrey, child: Icon(Icons.person, color: Colors.white)),
          title: const Text('Jane Smith', style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: const Text('Friend - +234 805 678 9012'),
          trailing: IconButton(icon: const Icon(Icons.delete_outline, color: Colors.red), onPressed: () {}),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () {},
            icon: const Icon(Icons.add),
            label: const Text('Add Emergency Contact'),
          ),
        ),
      ],
    );
  }
}

class _Settings extends StatelessWidget {
  const _Settings();

  @override
  Widget build(BuildContext context) {
    return const Column(
      children: [
        SwitchListTile.adaptive(value: true, onChanged: null, title: Text('Auto-share Rides', style: TextStyle(fontWeight: FontWeight.w600))),
        Divider(height: 1, indent: 16),
        SwitchListTile.adaptive(value: true, onChanged: null, title: Text('Emergency Alerts', style: TextStyle(fontWeight: FontWeight.w600))),
        Divider(height: 1, indent: 16),
        SwitchListTile.adaptive(value: false, onChanged: null, title: Text('Follow My Ride', style: TextStyle(fontWeight: FontWeight.w600))),
        Divider(height: 1, indent: 16),
        SwitchListTile.adaptive(value: true, onChanged: null, title: Text('Verify Rider (PIN)', style: TextStyle(fontWeight: FontWeight.w600))),
      ],
    );
  }
}
