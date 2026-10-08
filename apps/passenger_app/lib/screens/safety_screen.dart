import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:core/safety_preferences.dart';
import 'package:core/ui_primitives.dart';

class PassengerSafetyScreen extends StatelessWidget {
  const PassengerSafetyScreen({super.key});

  Future<void> _confirmAndCallEmergency(
    BuildContext context, {
    required String number,
    required String title,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Call $title?'),
        content: Text(
          'This will dial $number. Please confirm if you need emergency assistance.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red.shade700,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Call $number'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final uri = Uri.parse('tel:$number');
      try {
        final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
        if (!launched && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not launch dialer for $number.')),
          );
        }
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not launch dialer for $number.')),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveScaffold(
      body: Column(
        children: [
          PremiumHeader(
            title: 'Safety & Security',
            subtitle: 'Your peace of mind is our priority',
            onBack: Navigator.canPop(context) ? () => Navigator.maybePop(context) : null,
          ),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 800),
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
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              elevation: 0,
                              alignment: Alignment.centerLeft,
                            ),
                            onPressed: () => _confirmAndCallEmergency(
                              context,
                              number: '112',
                              title: 'National Emergency',
                            ),
                            icon: const Icon(Icons.emergency),
                            label: const Text('112\nNational Emergency',
                                style: TextStyle(fontWeight: FontWeight.w600, height: 1.2)),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.orange.shade50,
                              foregroundColor: Colors.orange.shade800,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              elevation: 0,
                              alignment: Alignment.centerLeft,
                            ),
                            onPressed: () => _confirmAndCallEmergency(
                              context,
                              number: '767',
                              title: 'State Emergency Line',
                            ),
                            icon: const Icon(Icons.phone),
                            label: const Text('767\nState Emergency Line',
                                style: TextStyle(fontWeight: FontWeight.w600, height: 1.2)),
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
                          _Tip(icon: Icons.share_location_outlined, text: 'Share active delivery details with friends or family'),
                          _Tip(icon: Icons.local_police_outlined, text: 'Trust your instincts and report suspicious activity'),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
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

class _Contacts extends StatefulWidget {
  const _Contacts();

  @override
  State<_Contacts> createState() => _ContactsState();
}

class _ContactsState extends State<_Contacts> {
  List<EmergencyContact> _contacts = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadContacts();
  }

  Future<void> _loadContacts() async {
    final loaded = await SafetyPreferences.instance.loadContacts();
    if (mounted) {
      setState(() {
        _contacts = loaded;
        _loading = false;
      });
    }
  }

  Future<void> _callContact(EmergencyContact contact) async {
    final uri = Uri.parse('tel:${contact.phone}');
    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not call ${contact.phone}')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not call ${contact.phone}')),
        );
      }
    }
  }

  Future<void> _addContact() async {
    final nameCtrl = TextEditingController();
    final relCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final added = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add emergency contact'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Name')),
            const SizedBox(height: 8),
            TextField(controller: relCtrl, decoration: const InputDecoration(labelText: 'Relationship')),
            const SizedBox(height: 8),
            TextField(controller: phoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone number')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (nameCtrl.text.trim().isNotEmpty && phoneCtrl.text.trim().isNotEmpty) {
                Navigator.pop(ctx, true);
              }
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (added == true && nameCtrl.text.trim().isNotEmpty && phoneCtrl.text.trim().isNotEmpty) {
      final newContact = EmergencyContact(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        name: nameCtrl.text.trim(),
        relationship: relCtrl.text.trim().isEmpty ? 'Emergency contact' : relCtrl.text.trim(),
        phone: phoneCtrl.text.trim(),
      );
      await SafetyPreferences.instance.addContact(newContact);
      await _loadContacts();
    }
  }

  Future<void> _removeContact(EmergencyContact contact) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove contact?'),
        content: Text('Remove ${contact.name} from your emergency contacts?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await SafetyPreferences.instance.removeContact(contact.id);
      await _loadContacts();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_contacts.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'No emergency contacts yet. Add someone we can reach if you need help.',
              style: TextStyle(color: Colors.grey.shade600, height: 1.4),
            ),
          )
        else
          for (var i = 0; i < _contacts.length; i++)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const CircleAvatar(backgroundColor: Colors.blueGrey, child: Icon(Icons.person, color: Colors.white)),
              title: Text(_contacts[i].name, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('${_contacts[i].relationship} · ${_contacts[i].phone}'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.call, color: Colors.green),
                    tooltip: 'Call ${_contacts[i].name}',
                    onPressed: () => _callContact(_contacts[i]),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    tooltip: 'Remove',
                    onPressed: () => _removeContact(_contacts[i]),
                  ),
                ],
              ),
            ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _addContact,
            icon: const Icon(Icons.add),
            label: const Text('Add Emergency Contact'),
          ),
        ),
      ],
    );
  }
}

class _Settings extends StatefulWidget {
  const _Settings();

  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  SafetySettings _settings = const SafetySettings();

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final loaded = await SafetyPreferences.instance.loadSettings();
    if (mounted) {
      setState(() => _settings = loaded);
    }
  }

  Future<void> _update(SafetySettings Function(SafetySettings current) updateFn) async {
    final updated = updateFn(_settings);
    setState(() => _settings = updated);
    await SafetyPreferences.instance.saveSettings(updated);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SwitchListTile.adaptive(
          value: _settings.autoShare,
          onChanged: (v) => _update((s) => s.copyWith(autoShare: v)),
          title: const Text('Auto-share Deliveries', style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: const Text('Share delivery details with emergency contacts automatically'),
        ),
        const Divider(height: 1, indent: 16),
        SwitchListTile.adaptive(
          value: _settings.emergencyAlerts,
          onChanged: (v) => _update((s) => s.copyWith(emergencyAlerts: v)),
          title: const Text('Emergency Alerts', style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: const Text('Enable safety alerts and emergency check-ins'),
        ),
        const Divider(height: 1, indent: 16),
        SwitchListTile.adaptive(
          value: _settings.followMyDelivery,
          onChanged: (v) => _update((s) => s.copyWith(followMyDelivery: v)),
          title: const Text('Follow My Delivery', style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: const Text('Send live tracking link updates to emergency contacts'),
        ),
        const Divider(height: 1, indent: 16),
        SwitchListTile.adaptive(
          value: _settings.verifyRider,
          onChanged: (v) => _update((s) => s.copyWith(verifyRider: v)),
          title: const Text('Verify Rider (PIN)', style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: const Text('Require 4-digit PIN confirmation upon rider arrival'),
        ),
      ],
    );
  }
}
