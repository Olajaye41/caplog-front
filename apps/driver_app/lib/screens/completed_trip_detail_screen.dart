import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/theme.dart';
import 'package:core/user_message.dart';
import 'package:core/utils/safe_map.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../api_config.dart';
import '../widgets/rate_customer_sheet.dart';
import 'package:core/ui_primitives.dart';

class RiderCompletedTripDetailScreen extends StatefulWidget {
  const RiderCompletedTripDetailScreen({super.key});

  @override
  State<RiderCompletedTripDetailScreen> createState() =>
      _RiderCompletedTripDetailScreenState();
}

class _RiderCompletedTripDetailScreenState
    extends State<RiderCompletedTripDetailScreen> {
  int? _localCustomerRating;

  @override
  Widget build(BuildContext context) {
    final ride = _extractRide(
      ModalRoute.of(context)?.settings.arguments,
    );
    final pickup = _string(ride, 'pickup_address');
    final dropoff = _string(ride, 'dropoff_address');
    final package = _string(ride, 'package_description', 'Package delivery');
    final weight = _double(ride, 'package_weight_kg');
    final instructions = _string(ride, 'delivery_instructions', 'No special instructions');
    final recipient = _string(ride, 'recipient_name');
    final recipientPhone = _string(ride, 'recipient_phone');
    final fare = _double(ride, 'total') ?? _double(ride, 'fare') ?? 0;
    final idLabel = 'Delivery #${ride['id'] ?? '--'}';
    final status = _string(ride, 'status', 'completed');
    final completedAt = _parseDate(ride['completed_at']) ??
        _parseDate(ride['updated_at']) ??
        DateTime.now();
    final distanceKm =
        _double(ride, 'distance_km')?.toStringAsFixed(1) ?? '--';
    final passenger = safeMap(ride['passenger']);
    final passengerName = _resolvePassengerName(ride, passenger);
    final passengerPhone = _resolvePassengerContact(ride, passenger);
    final photoUrl =
        _resolveMediaUrl(_resolveDeliveryPhotoUrl(ride));
    final ratingValue = _localCustomerRating ?? ride['customer_rating'];

    return ResponsiveScaffold(
      appBar: AppBar(
        title: const Text('Delivery details'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F1F3C),
        elevation: 0,
      ),
      backgroundColor: AppTheme.primarySoft,
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _HeaderCard(
              idLabel: idLabel,
              status: status,
              dateLabel: DateFormat('MMM d, yyyy • h:mm a').format(completedAt),
              amount: 'NGN ${fare.toStringAsFixed(0)}',
              distance: '$distanceKm km',
            ),
            const SizedBox(height: 16),
            _Section(
              title: 'Route',
              children: [
                _LocationTile(
                  label: 'Pickup',
                  value: pickup,
                  color: AppTheme.primary,
                ),
                const Divider(height: 20),
                _LocationTile(
                  label: 'Drop-off',
                  value: dropoff,
                  color: AppTheme.secondary,
                ),
              ],
            ),
            const SizedBox(height: 16),
            _Section(
              title: 'Package',
              children: [
                _InfoRow(label: 'Item', value: package),
                if (weight != null) ...[
                  const SizedBox(height: 8),
                  _InfoRow(
                    label: 'Weight',
                    value: '${weight.toStringAsFixed(weight % 1 == 0 ? 0 : 1)} kg',
                  ),
                ],
                const SizedBox(height: 8),
                _InfoRow(label: 'Recipient', value: recipient),
                const SizedBox(height: 8),
                _InfoRow(label: 'Phone', value: recipientPhone),
                const SizedBox(height: 8),
                _InfoRow(label: 'Notes', value: instructions),
              ],
            ),
            const SizedBox(height: 16),
            _Section(
              title: 'Customer',
              children: [
                _InfoRow(
                  label: 'Name',
                  value: passengerName,
                ),
                _InfoRow(
                  label: 'Contact',
                  value: passengerPhone,
                ),
                if (ratingValue != null) ...[
                  const SizedBox(height: 8),
                  _InfoRow(
                    label: 'Your rating',
                    value: '★ $ratingValue / 5',
                  ),
                ] else ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.star_outline_rounded, size: 18),
                      label: const Text('Rate Customer'),
                      onPressed: () async {
                        final rideId = _int(ride, 'id');
                        if (rideId != null) {
                          final rated = await RateCustomerSheet.show(
                            context,
                            rideId: rideId,
                          );
                          if (rated == true && mounted) {
                            setState(() {
                              _localCustomerRating = 5;
                            });
                          }
                        }
                      },
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 16),
            _Section(
              title: 'Delivery proof',
              children: [
                if (photoUrl != null && photoUrl.trim().isNotEmpty)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: AspectRatio(
                      aspectRatio: 4 / 3,
                      child: Image.network(
                        photoUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _EmptyPhoto(),
                        loadingBuilder: (ctx, child, progress) {
                          if (progress == null) return child;
                          return const Center(
                            child: CircularProgressIndicator(strokeWidth: 2),
                          );
                        },
                      ),
                    ),
                  )
                else
                  const _EmptyPhoto(),
              ],
            ),
            const SizedBox(height: 16),
            _Section(
              title: 'Support',
              children: [
                Text(
                  'Need help with this delivery? Create a support ticket and our team will follow up.',
                  style: const TextStyle(color: AppTheme.muted),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _openSupportSheet(context, ride),
                    icon: const Icon(Icons.help_outline),
                    label: const Text('Report an issue'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Map<String, dynamic> _extractRide(dynamic args) {
    if (args is Map && args['ride'] is Map) {
      return safeMap(args['ride']);
    }
    return const {};
  }

  Future<void> _openSupportSheet(
    BuildContext context,
    Map<String, dynamic> ride,
  ) async {
    final auth = context.read<AuthStore>();
    final token = auth.token;
    if (token == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please log in to contact support.')),
      );
      return;
    }

    final submitted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => _SupportTicketSheet(
        ride: ride,
        token: token,
        onSubmitted: () => Navigator.of(sheetCtx).pop(true),
      ),
    );
    if (submitted == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Support ticket submitted.'),
        ),
      );
    }
  }
}

class SupportReason {
  const SupportReason(this.value, this.label);
  final String value;
  final String label;
}

const List<SupportReason> _riderSupportReasons = [
  SupportReason('pickup_issue', 'Pickup issue'),
  SupportReason('dropoff_issue', 'Drop-off issue'),
  SupportReason('recipient_unreachable', 'Recipient unreachable'),
  SupportReason('payment_issue', 'Payment issue'),
  SupportReason('safety_concern', 'Safety concern'),
  SupportReason('app_bug', 'App issue'),
  SupportReason('other', 'Other'),
];

class _SupportTicketSheet extends StatefulWidget {
  const _SupportTicketSheet({
    required this.ride,
    required this.token,
    required this.onSubmitted,
  });

  final Map<String, dynamic> ride;
  final String token;
  final VoidCallback onSubmitted;

  @override
  State<_SupportTicketSheet> createState() => _SupportTicketSheetState();
}

class _SupportTicketSheetState extends State<_SupportTicketSheet> {
  final TextEditingController _noteController = TextEditingController();
  SupportReason? _selectedReason;
  bool _submitting = false;

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (_selectedReason == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pick a reason to continue.')),
      );
      return;
    }
    setState(() => _submitting = true);
    final note = _noteController.text.trim();
    final message = note.isNotEmpty
        ? note
        : 'Support reason: ${_selectedReason!.label}';
    try {
      final api = ApiClient(baseUrl: apiBase, authToken: widget.token);
      await api.post('/support/tickets', {
        'ride_id': widget.ride['id'],
        'type': _selectedReason!.value,
        'subject': _selectedReason!.label,
        'message': message,
        'channel': 'driver_app',
        'priority': 'normal',
      });
      if (!mounted) return;
      widget.onSubmitted();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            userMessage(
              err,
              fallback: 'Unable to submit ticket. Please try again.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return SheetSurface(
      padding: EdgeInsets.fromLTRB(20, 8, 20, bottom + 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Support ticket',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _riderSupportReasons.map((reason) {
              final selected = reason == _selectedReason;
              return ChoiceChip(
                label: Text(reason.label),
                selected: selected,
                onSelected: (_) {
                  setState(() => _selectedReason = reason);
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _noteController,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: 'Add details (optional)',
              filled: true,
              fillColor: AppTheme.primarySoft,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _submitting ? null : _submit,
              child: _submitting
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Submit ticket'),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({
    required this.idLabel,
    required this.status,
    required this.dateLabel,
    required this.amount,
    required this.distance,
  });

  final String idLabel;
  final String status;
  final String dateLabel;
  final String amount;
  final String distance;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                idLabel,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                  color: Color(0xFF0F1F3C),
                ),
              ),
              const Spacer(),
              _StatusChip(label: status),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            dateLabel,
            style: const TextStyle(color: AppTheme.muted),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _HeaderPill(label: 'Total', value: amount),
              const SizedBox(width: 12),
              _HeaderPill(label: 'Distance', value: distance),
            ],
          )
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}

class _LocationTile extends StatelessWidget {
  const _LocationTile({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            label == 'Pickup'
                ? Icons.place_outlined
                : Icons.flag_outlined,
            color: color,
            size: 18,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  color: AppTheme.muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                value,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F1F3C),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(label, style: const TextStyle(color: AppTheme.muted)),
        const Spacer(),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: Color(0xFF0F1F3C),
            ),
          ),
        ),
      ],
    );
  }
}

class _HeaderPill extends StatelessWidget {
  const _HeaderPill({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: AppTheme.primarySoft,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              value,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: Color(0xFF0F1F3C),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: const TextStyle(
                color: AppTheme.muted,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.primarySoft,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Text(
        label.toUpperCase(),
        style: const TextStyle(
          color: AppTheme.primary,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
      ),
    );
  }
}

class _EmptyPhoto extends StatelessWidget {
  const _EmptyPhoto();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 180,
      decoration: BoxDecoration(
        color: AppTheme.primarySoft,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.primarySoft),
      ),
    );
  }
}

String _string(Map<String, dynamic> data, String key, [String fallback = '--']) {
  final value = data[key];
  if (value == null) return fallback;
  if (value is String) return value;
  return value.toString();
}

int? _int(Map<String, dynamic> data, String key) {
  final value = data[key];
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

double? _double(Map<String, dynamic> data, String key) {
  final value = data[key];
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

DateTime? _parseDate(dynamic value) {
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  return null;
}

String _resolvePassengerName(
  Map<String, dynamic> ride,
  Map<String, dynamic> passenger,
) {
  return _firstStringValue(
        passenger,
        const ['full_name', 'name', 'first_name', 'display_name', 'customer_name'],
      ) ??
      _firstStringValue(
        ride,
        const [
          'passenger_name',
          'rider_name',
          'customer_name',
          'recipient_name',
          'name',
        ],
      ) ??
      'Customer';
}

String _resolvePassengerContact(
  Map<String, dynamic> ride,
  Map<String, dynamic> passenger,
) {
  return _firstStringValue(
        passenger,
        const ['phone', 'mobile', 'contact', 'cellphone', 'telephone'],
      ) ??
      _firstStringValue(
        ride,
        const [
          'passenger_phone',
          'rider_phone',
          'customer_phone',
          'phone',
          'contact',
          'mobile',
        ],
      ) ??
      '--';
}

String? _resolveDeliveryPhotoUrl(Map<String, dynamic> ride) {
  return _firstStringValue(
    ride,
    const [
      'delivery_photo_url',
      'delivery_photo_path',
      'delivery_photo',
      'delivery_proof_url',
      'delivery_proof_path',
      'delivery_proof',
      'proof_image_url',
      'proof_image',
      'delivery_image',
    ],
  );
}

String? _resolveMediaUrl(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.host.isEmpty) return trimmed;
    final api = Uri.parse(apiBase);
    if (_shouldRewriteHost(uri.host, api.host) || uri.scheme != api.scheme) {
      return _replaceHost(uri, _apiHost());
    }
    if (uri.path.startsWith('/storage/')) {
      return '${_apiHost()}/media/${uri.path.substring('/storage/'.length)}';
    }
    return trimmed;
  }
  final base = _apiHost();
  final normalized = _normalizeMediaPath(trimmed);
  if (normalized.startsWith('/')) return '$base$normalized';
  if (normalized.startsWith('storage/')) return '$base/$normalized';
  return '$base/$normalized';
}

bool _isLoopbackHost(String host) {
  final normalized = host.toLowerCase();
  return normalized == 'localhost' ||
      normalized == '127.0.0.1' ||
      normalized == '0.0.0.0';
}

bool _shouldRewriteHost(String host, String apiHost) {
  final normalized = host.toLowerCase();
  final apiNormalized = apiHost.toLowerCase();
  return _isLoopbackHost(host) ||
      normalized == apiNormalized ||
      normalized.endsWith('caplogdeliveries.com');
}

String _normalizeMediaPath(String path) {
  var value = path;
  if (value.startsWith('public/')) {
    value = value.substring('public/'.length);
  }
  if (value.startsWith('storage/app/public/')) {
    value = value.substring('storage/app/public/'.length);
  }
  if (value.startsWith('app/public/')) {
    value = value.substring('app/public/'.length);
  }
  if (value.startsWith('storage/public/')) {
    value = value.substring('storage/public/'.length);
  }
  if (value.startsWith('/storage/')) {
    value = '/media/${value.substring('/storage/'.length)}';
  } else if (value.startsWith('storage/')) {
    value = 'media/${value.substring('storage/'.length)}';
  }
  return value;
}

String _apiHost() {
  final uri = Uri.parse(apiBase);
  final port = uri.hasPort ? ':${uri.port}' : '';
  return '${uri.scheme}://${uri.host}$port';
}

String _replaceHost(Uri uri, String base) {
  final suffix = uri.hasPort ? ':${uri.port}' : '';
  final original = '${uri.scheme}://${uri.host}$suffix';
  return uri.toString().replaceFirst(original, base);
}

String? _firstStringValue(
  Map<String, dynamic> data,
  Iterable<String> keys,
) {
  for (final key in keys) {
    final value = _extractString(data[key]);
    if (value != null) return value;
  }
  return null;
}

String? _extractString(dynamic raw) {
  if (raw == null) return null;
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    return trimmed;
  }
  if (raw is num) return raw.toString();
  if (raw is Map) {
    for (final key in const ['full_name','name','label','value','url','path','photo','phone']) {
      final text = raw[key];
      if (text is String && text.trim().isNotEmpty) {
        return text.trim();
      }
    }
    return null;
  }
  return raw.toString();
}

