import 'package:flutter/material.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/user_message.dart';
import 'package:provider/provider.dart';
import '../api_config.dart';

class RiderSafetyScreen extends StatelessWidget {
  const RiderSafetyScreen({super.key});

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
                ElevatedButton(
                  onPressed: () => Navigator.pushNamed(context, '/sos'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red.shade600,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    elevation: 0,
                  ),
                  child: const Text('Report Safety Incident', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
                const SizedBox(height: 12),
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
                        onPressed: () {},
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
                        onPressed: () {},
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
                const _SectionTitle(title: 'Safety Features'),
                const SurfaceCard(padding: EdgeInsets.zero, child: _Features()),
                const SizedBox(height: 24),
                const _SectionTitle(title: 'Safety Tips'),
                SurfaceCard(
                  child: Column(
                    children: [
                      _Tip(icon: Icons.verified_user_outlined, text: 'Verify sender/recipient details before accepting cargo'),
                      _Tip(icon: Icons.lock_outline, text: 'Keep delivery box secured during transit'),
                      _Tip(icon: Icons.share_location_outlined, text: 'Share delivery details with someone you trust'),
                      _Tip(icon: Icons.local_police_outlined, text: 'Trust your instincts and avoid suspicious environments'),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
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

class _EmergencyContact {
  _EmergencyContact({this.id, required this.name, required this.relationship, required this.phone});
  final int? id;
  final String name;
  final String relationship;
  final String phone;
}

class _Contacts extends StatefulWidget {
  const _Contacts();

  @override
  State<_Contacts> createState() => _ContactsState();
}

class _ContactsState extends State<_Contacts> {
  List<_EmergencyContact> _contacts = [];
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadContacts();
  }

  Future<void> _loadContacts() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final token = context.read<AuthStore>().token;
      if (token == null) return;
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      final res = await api.get('/sos/contacts');
      if (!mounted) return;
      if (res is Map && res['contacts'] is List) {
        final list = (res['contacts'] as List).map((c) {
          final m = c as Map;
          return _EmergencyContact(
            id: m['id'] is int ? m['id'] as int : int.tryParse(m['id']?.toString() ?? ''),
            name: m['name']?.toString() ?? '',
            relationship: 'Emergency contact',
            phone: m['phone']?.toString() ?? '',
          );
        }).toList();
        setState(() => _contacts = list);
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Failed to load contacts');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addContact() async {
    final nameCtrl = TextEditingController();
    final relCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final messenger = ScaffoldMessenger.of(context);
    final auth = context.read<AuthStore>();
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
      try {
        final token = auth.token;
        final api = ApiClient(baseUrl: apiBase, authToken: token);
        final res = await api.post('/sos/contacts/add', {
          'name': nameCtrl.text.trim(),
          'phone': phoneCtrl.text.trim(),
        });
        if (!mounted) return;
        if (res is Map && res['contact'] is Map) {
          final m = res['contact'] as Map;
          setState(() {
            _contacts.add(_EmergencyContact(
              id: m['id'] is int ? m['id'] as int : int.tryParse(m['id']?.toString() ?? ''),
              name: m['name']?.toString() ?? nameCtrl.text.trim(),
              relationship: relCtrl.text.trim().isEmpty ? 'Emergency contact' : relCtrl.text.trim(),
              phone: m['phone']?.toString() ?? phoneCtrl.text.trim(),
            ));
          });
        } else {
          await _loadContacts();
        }
      } catch (err) {
        if (!mounted) return;
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              userMessage(
                err,
                fallback: 'Failed to save emergency contact. Please try again.',
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> _removeContact(int index) async {
    final contact = _contacts[index];
    final messenger = ScaffoldMessenger.of(context);
    final auth = context.read<AuthStore>();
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
      if (contact.id != null) {
        try {
          final token = auth.token;
          final api = ApiClient(baseUrl: apiBase, authToken: token);
          await api.post('/sos/contacts/remove', {'contact_id': contact.id});
        } catch (err) {
          if (!mounted) return;
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                userMessage(
                  err,
                  fallback: 'Failed to remove contact. Please try again.',
                ),
              ),
            ),
          );
          return;
        }
      }
      if (mounted) {
        setState(() => _contacts.removeAt(index));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_loading && _contacts.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_error != null && _contacts.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(_error!, style: const TextStyle(color: Colors.red)),
                ),
                TextButton(onPressed: _loadContacts, child: const Text('Retry')),
              ],
            ),
          )
        else if (_contacts.isEmpty)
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
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline, color: Colors.red),
                onPressed: () => _removeContact(i),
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

class _Features extends StatefulWidget {
  const _Features();

  @override
  State<_Features> createState() => _FeaturesState();
}

class _FeaturesState extends State<_Features> {
  bool _dashcam = false;
  bool _shareTrip = true;
  bool _emergencyAlerts = true;
  bool _autoRecord = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SwitchListTile.adaptive(
          value: _dashcam,
          onChanged: (v) => setState(() => _dashcam = v),
          title: const Text('Dashcam Recording', style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: const Text('Records delivery video. Off until you turn it on.'),
        ),
        const Divider(height: 1, indent: 16),
        SwitchListTile.adaptive(
          value: _shareTrip,
          onChanged: (v) => setState(() => _shareTrip = v),
          title: const Text('Share Delivery Details', style: TextStyle(fontWeight: FontWeight.w600)),
        ),
        const Divider(height: 1, indent: 16),
        SwitchListTile.adaptive(
          value: _emergencyAlerts,
          onChanged: (v) => setState(() => _emergencyAlerts = v),
          title: const Text('Emergency Alerts', style: TextStyle(fontWeight: FontWeight.w600)),
        ),
        const Divider(height: 1, indent: 16),
        SwitchListTile.adaptive(
          value: _autoRecord,
          onChanged: (v) => setState(() => _autoRecord = v),
          title: const Text('Auto-Record Incidents', style: TextStyle(fontWeight: FontWeight.w600)),
        ),
      ],
    );
  }
}
