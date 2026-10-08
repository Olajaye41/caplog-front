import 'package:core/auth_store.dart';
import 'package:core/api_service.dart';
import 'package:core/user_message.dart';
import 'package:core/theme.dart';
import 'package:core/utils/safe_map.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:core/ui_primitives.dart';

class RiderDocumentsScreen extends StatefulWidget {
  const RiderDocumentsScreen({super.key});

  @override
  State<RiderDocumentsScreen> createState() => _RiderDocumentsScreenState();
}

class _RiderDocumentsScreenState extends State<RiderDocumentsScreen> {
  bool _loading = true;
  bool _submitting = false;
  String? _error;
  Map<String, dynamic> _docs = {}; // type -> {status, rejection_reason}

  final _requiredTypes = const [
    'national_id',
    'motorcycle_license',
    'bike_registration',
    'bike_insurance',
    'profile_photo',
    'bike_photo_front',
    'bike_photo_back',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final token = context.read<AuthStore>().token;
    if (token == null) {
      setState(() {
        _loading = false;
        _error = 'Not authenticated';
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final api = ApiService(token: token);
      final res = await api.get('driver/onboarding/documents');
      final rawDocs = (safeMap(res)['documents'] as List<dynamic>?) ?? [];
      final list = rawDocs.map(safeMap).toList();
      final merged = <String, dynamic>{};
      for (final doc in list) {
        final type = doc['type']?.toString();
        if (type != null && type.isNotEmpty) {
          merged[type] = doc;
        }
      }
      _docs = merged;
      if (!mounted) return;
      setState(() {
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = userMessage(e, fallback: 'Unable to load documents right now.');
      });
    }
  }

  bool get _allRequiredPresent {
    for (final t in _requiredTypes) {
      if (!_docs.containsKey(t)) return false;
    }
    return true;
  }

  bool get _allRequiredApproved {
    for (final type in _requiredTypes) {
      if (safeMap(_docs[type])['status'] != 'approved') return false;
    }
    return true;
  }

  Future<void> _upload(String type) async {
    final authStore = context.read<AuthStore>();
    final token = authStore.token;
    if (token == null) return;

    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    final bytes = await picked.readAsBytes();

    try {
      final api = ApiService(token: token);
      await api.uploadFile(
        'driver/onboarding/documents/upload',
        bytes: bytes,
        filename: picked.name,
        fieldName: 'file', // must match Laravel validation: 'file'
        fields: {
          'type': type,
        },
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(userMessage(e, fallback: 'Upload failed. Please try again.'))),
      );
    }
  }

  Future<void> _continue() async {
    if (!_allRequiredApproved) return;

    final authStore = context.read<AuthStore>();
    final token = authStore.token;
    if (token == null) return;

    setState(() => _submitting = true);
    try {
      final api = ApiService(token: token);
      await api.post('driver/onboarding/documents/complete', {});
      await authStore.refreshProfile(baseUrl: ApiService.baseUrl);
      if (!mounted) return;
      Navigator.of(context).pushReplacementNamed('/onboarding/bank');
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = userMessage(e));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ResponsiveScaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(
        title: const Text('Upload documents'),
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Verification documents',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Upload clear photos of your ID, license and bike.',
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: AppTheme.muted),
                    ),
                    const SizedBox(height: 16),
                    if (_error != null) ...[
                      Text(
                        _error!,
                        style: const TextStyle(
                          color: Colors.red,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    ..._requiredTypes.map((type) {
                      final doc = safeMap(_docs[type]);
                      final status =
                          (doc['status'] ?? 'not_uploaded').toString();
                      final rejection = doc['rejection_reason']?.toString();

                      Color chipColor;
                      String chipLabel;
                      switch (status) {
                        case 'approved':
                          chipColor = AppTheme.success;
                          chipLabel = 'Approved';
                          break;
                        case 'pending':
                          chipColor = AppTheme.warning;
                          chipLabel = 'Pending';
                          break;
                        case 'rejected':
                          chipColor = AppTheme.error;
                          chipLabel = 'Rejected';
                          break;
                        default:
                          chipColor = AppTheme.muted;
                          chipLabel = 'Not uploaded';
                      }

                      String titleText;
                      String subtitle;
                      switch (type) {
                        case 'national_id':
                          titleText = 'Government ID';
                          subtitle = 'National ID, passport or voter\'s card.';
                          break;
                        case 'motorcycle_license':
                          titleText = 'Motorcycle license';
                          subtitle = 'Valid motorcycle driving license.';
                          break;
                        case 'bike_registration':
                          titleText = 'Bike registration';
                          subtitle = 'Registration papers for this bike.';
                          break;
                        case 'bike_insurance':
                          titleText = 'Bike insurance';
                          subtitle = 'Proof of valid insurance.';
                          break;
                        case 'profile_photo':
                          titleText = 'Profile photo';
                          subtitle = 'Clear photo of your face (no helmet).';
                          break;
                        case 'bike_photo_front':
                          titleText = 'Bike photo (front)';
                          subtitle =
                              'Front view, plate clearly visible if possible.';
                          break;
                        case 'bike_photo_back':
                          titleText = 'Bike photo (back)';
                          subtitle = 'Back view with plate visible.';
                          break;
                        default:
                          titleText = type;
                          subtitle = '';
                      }

                      return Card(
                        margin: const EdgeInsets.only(bottom: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(AppTheme.rMd),
                        ),
                        child: ListTile(
                          title: Text(titleText),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (subtitle.isNotEmpty) Text(subtitle),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: chipColor.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      chipLabel,
                                      style: TextStyle(
                                        color: chipColor,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                  if (rejection != null &&
                                      rejection.isNotEmpty) ...[
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        rejection,
                                        style: const TextStyle(
                                          color: Colors.red,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                          trailing: TextButton(
                            onPressed: () => _upload(type),
                            child: Text(
                              status == 'approved' ? 'Re-upload' : 'Upload',
                            ),
                          ),
                        ),
                      );
                    }),
                    if (_allRequiredPresent && !_allRequiredApproved) ...[
                      const SizedBox(height: 4),
                      const Text(
                        'You can continue after every required document has been approved. Re-upload any rejected document.',
                        style: TextStyle(
                          color: AppTheme.warning,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: !_allRequiredApproved || _submitting
                            ? null
                            : _continue,
                        child: _submitting
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Continue'),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
