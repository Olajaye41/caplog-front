import 'dart:convert';
import 'dart:typed_data';

import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/theme.dart';
import 'package:core/user_message.dart';
import 'package:core/utils/safe_map.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../api_config.dart';
import 'package:core/ui_primitives.dart';

class RiderEditProfileScreen extends StatefulWidget {
  const RiderEditProfileScreen({super.key});

  @override
  State<RiderEditProfileScreen> createState() =>
      _RiderEditProfileScreenState();
}

class _RiderEditProfileScreenState extends State<RiderEditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _firstNameCtrl = TextEditingController();
  final _lastNameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _licenseCtrl = TextEditingController();
  DateTime? _licenseExpiry;
  XFile? _avatarFile;
  Uint8List? _avatarBytes;
  bool _uploadingAvatar = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _populateFields());
  }

  void _populateFields() {
    final user = context.read<AuthStore>().user ?? {};
    final profile = safeMap(user['profile']);
    final rider = safeMap(user['driver']);
    final fullName =
        profile['full_name']?.toString() ?? user['name']?.toString() ?? '';
    final parts = fullName.trim().split(' ');
    _firstNameCtrl.text = parts.isNotEmpty ? parts.first : '';
    _lastNameCtrl.text = parts.length > 1 ? parts.sublist(1).join(' ') : '';
    _emailCtrl.text = (user['email'] ?? '').toString();
    _phoneCtrl.text = (profile['phone'] ?? '').toString();
    _addressCtrl.text = (profile['home_address'] ?? '').toString();
    _licenseCtrl.text = (rider['license_number'] ?? '').toString();
    final expiry = rider['license_expiry']?.toString();
    if (expiry != null && expiry.isNotEmpty) {
      _licenseExpiry = DateTime.tryParse(expiry);
    }
  }

  @override
  void dispose() {
    _firstNameCtrl.dispose();
    _lastNameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _licenseCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickExpiryDate() async {
    final initial =
        _licenseExpiry ?? DateTime.now().add(const Duration(days: 365));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() => _licenseExpiry = picked);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final auth = context.read<AuthStore>();
    final token = auth.token;
    if (token == null) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please login to update profile.')),
      );
      return;
    }
    try {
      if (_avatarFile != null) {
        await _submitMultipart(token);
      } else {
        final api = ApiClient(baseUrl: apiBase, authToken: token);
        await api.post('/profile', {
          'first_name': _firstNameCtrl.text.trim(),
          'last_name': _lastNameCtrl.text.trim(),
          'email': _emailCtrl.text.trim(),
          'phone': _phoneCtrl.text.trim(),
          'home_address': _addressCtrl.text.trim(),
          'license_number': _licenseCtrl.text.trim(),
          if (_licenseExpiry != null)
            'license_expiry': DateFormat('yyyy-MM-dd').format(_licenseExpiry!),
        });
      }
      await auth.refreshProfile(baseUrl: apiBase);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile updated')),
      );
      Navigator.pop(context);
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            userMessage(
              err,
              fallback: 'Unable to update profile. Please try again.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _pickAvatar() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    setState(() {
      _avatarFile = picked;
      _avatarBytes = bytes;
    });
  }

  Future<void> _submitMultipart(String token) async {
    setState(() => _uploadingAvatar = true);
    try {
      final uri = Uri.parse('$apiBase/profile');
      final request = http.MultipartRequest('POST', uri);
      request.headers['Authorization'] = 'Bearer $token';
      request.headers['Accept'] = 'application/json';
      request.fields.addAll({
        'first_name': _firstNameCtrl.text.trim(),
        'last_name': _lastNameCtrl.text.trim(),
        'email': _emailCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'home_address': _addressCtrl.text.trim(),
        'license_number': _licenseCtrl.text.trim(),
        if (_licenseExpiry != null)
          'license_expiry': DateFormat('yyyy-MM-dd').format(_licenseExpiry!),
      });
      if (_avatarFile != null && _avatarBytes != null) {
        request.files.add(
          http.MultipartFile.fromBytes(
            'avatar',
            _avatarBytes!,
            filename: _avatarFile!.name,
          ),
        );
      }
      final response = await http.Response.fromStream(await request.send());
      if (response.statusCode == 401) {
        throw Exception('Unauthorized');
      }
      if (response.statusCode >= 400) {
        final body =
            response.body.isNotEmpty ? jsonDecode(response.body) : null;
        throw Exception(_extractErrorMessage(body));
      }
    } finally {
      if (mounted) {
        setState(() => _uploadingAvatar = false);
      }
    }
  }

  String _extractErrorMessage(dynamic body) {
    if (body is Map) {
      final errors = body['errors'];
      if (errors is Map && errors.isNotEmpty) {
        final first = errors.values.first;
        if (first is List && first.isNotEmpty) return first.first.toString();
      }
      final message = body['message'];
      if (message is String && message.isNotEmpty) return message;
    }
    if (body is String && body.isNotEmpty) return body;
    return 'Request failed';
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthStore>();
    final user = auth.user ?? {};
    final profile = safeMap(user['profile']);
    final rider = safeMap(user['driver']);
    final fullName = profile['full_name']?.toString() ??
        user['name']?.toString() ??
        'Rider';
    final avatarUrl = _resolveAvatarUrl({...user, ...profile});
    final ImageProvider? avatarImage;
    if (_avatarBytes != null) {
      avatarImage = MemoryImage(_avatarBytes!);
    } else if (avatarUrl != null) {
      avatarImage = NetworkImage(avatarUrl);
    } else {
      avatarImage = null;
    }

    final rating = (rider['rating'] is num)
        ? (rider['rating'] as num).toStringAsFixed(1)
        : '5.0';
    final trips = rider['trips_count']?.toString() ?? '0';
    final backgroundStatus =
        (rider['background_check_status'] ?? 'Verified').toString();
    final insuranceStatus =
        (rider['insurance_status'] ?? 'Pending Review').toString();

    return ResponsiveScaffold(
      body: Column(
        children: [
          PremiumHeader(
            title: 'Edit Profile',
            subtitle: 'Update your personal and professional information',
            onBack: () => Navigator.maybePop(context),
            bottom: SlideUpItem(
              index: 0,
              child: SurfaceCard(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: _pickAvatar,
                      child: Stack(
                        alignment: Alignment.bottomRight,
                        children: [
                          CircleAvatar(
                            radius: 40,
                            backgroundColor:
                                AppTheme.primary.withValues(alpha: 0.1),
                            backgroundImage: avatarImage,
                            child: avatarImage == null
                                ? Text(
                                    profile['full_name']
                                                ?.toString()
                                                .isNotEmpty ==
                                            true
                                        ? profile['full_name']
                                            .toString()
                                            .characters
                                            .first
                                            .toUpperCase()
                                        : 'D',
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 28,
                                        color: AppTheme.primary),
                                  )
                                : null,
                          ),
                          if (_uploadingAvatar)
                            const Positioned.fill(
                                child: Center(
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2))),
                          Container(
                            decoration: BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                                border: Border.all(
                                    color: AppTheme.border, width: 2)),
                            padding: const EdgeInsets.all(4),
                            child: const Icon(Icons.camera_alt_rounded,
                                size: 14, color: AppTheme.primary),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(fullName,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 18)),
                          const SizedBox(height: 4),
                          Text('Rating $rating • $trips deliveries',
                              style: const TextStyle(
                                  color: AppTheme.muted,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: SafeArea(
              top: false,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
                children: [
                  SurfaceCard(
                    padding: const EdgeInsets.all(24),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        children: [
                          _LabeledField(
                            label: 'First Name',
                            controller: _firstNameCtrl,
                            icon: Icons.person_outline,
                          ),
                          const SizedBox(height: 16),
                          _LabeledField(
                            label: 'Last Name',
                            controller: _lastNameCtrl,
                            icon: Icons.person_outline,
                          ),
                          const SizedBox(height: 16),
                          _LabeledField(
                            label: 'Email Address',
                            controller: _emailCtrl,
                            icon: Icons.mail_outline,
                            keyboardType: TextInputType.emailAddress,
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Enter your email';
                              }
                              if (!value.contains('@')) {
                                return 'Enter a valid email';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),
                          _LabeledField(
                            label: 'Phone Number',
                            controller: _phoneCtrl,
                            icon: Icons.call_outlined,
                            keyboardType: TextInputType.phone,
                          ),
                          const SizedBox(height: 16),
                          _LabeledField(
                            label: 'Home Address',
                            controller: _addressCtrl,
                            icon: Icons.location_on_outlined,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  SurfaceCard(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Rider License',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 16),
                        _LabeledField(
                          label: 'License Number',
                          controller: _licenseCtrl,
                          icon: Icons.badge_outlined,
                          requiredField: false,
                        ),
                        const SizedBox(height: 16),
                        GestureDetector(
                          onTap: _pickExpiryDate,
                          child: AbsorbPointer(
                            child: TextFormField(
                              style: const TextStyle(fontSize: 16),
                              decoration: InputDecoration(
                                labelText: 'Expiry Date',
                                prefixIcon: const Icon(Icons.event),
                                filled: true,
                                fillColor: AppTheme.bg,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: BorderSide.none,
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: BorderSide.none,
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: const BorderSide(
                                    color: AppTheme.primary,
                                    width: 2,
                                  ),
                                ),
                                errorBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  borderSide: const BorderSide(
                                    color: AppTheme.error,
                                    width: 1,
                                  ),
                                ),
                              ),
                              controller: TextEditingController(
                                text: _licenseExpiry == null
                                    ? ''
                                    : DateFormat('MMM d, yyyy')
                                        .format(_licenseExpiry!),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        const Text(
                          'Document Status',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _StatusRow(
                          label: 'Rider License',
                          value: _licenseCtrl.text.isNotEmpty
                              ? 'Verified'
                              : 'Pending',
                        ),
                        _StatusRow(
                          label: 'Background Check',
                          value: backgroundStatus,
                        ),
                        _StatusRow(
                          label: 'Insurance',
                          value: insuranceStatus,
                        ),
                        const SizedBox(height: 16),
                        OutlinedButton.icon(
                          onPressed: () =>
                              ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Upload coming soon')),
                          ),
                          icon: const Icon(Icons.cloud_upload_outlined),
                          label: const Text('Upload License Photo'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton(
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? const SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation(Colors.white),
                            ),
                          )
                        : const Text('Save Changes'),
                  ),
                  const SizedBox(height: 16),
                  TextButton(
                    onPressed: _saving ? null : _deleteAccount,
                    child: const Text(
                      'Deactivate Rider Account',
                      style: TextStyle(color: Colors.redAccent),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteAccount() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Account?'),
        content: const Text(
          'This action is permanent and will erase all your personal data, driving records, delivery history, and wallet information from our servers.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Delete Permanently',
              style: TextStyle(color: Colors.redAccent),
            ),
          ),
        ],
      ),
    );

    if (confirm != true) return;
    if (!mounted) return;

    final auth = context.read<AuthStore>();
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      final token = auth.token;
      if (token == null) throw Exception('Session expired');

      final api = ApiClient(baseUrl: apiBase, authToken: token);
      await api.delete('/profile');

      await auth.logout();
      if (!mounted) return;

      messenger.showSnackBar(
        const SnackBar(content: Text('Your account has been deleted.')),
      );
    } catch (err) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            userMessage(
              err,
              fallback: 'Unable to delete account. Please try again.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _resolveAvatarUrl(Map<String, dynamic> profile) {
    final raw = profile['avatar_url'] ??
        profile['avatar'] ??
        profile['photo'] ??
        profile['profile_image'] ??
        profile['profile_photo'] ??
        profile['image'];
    final value = raw?.toString().trim();
    if (value == null || value.isEmpty) return null;
    if (value.startsWith('http://') || value.startsWith('https://')) {
      final uri = Uri.tryParse(value);
      if (uri == null || uri.host.isEmpty) return value;
      final api = Uri.parse(apiBase);
      if (uri.path.startsWith('/storage/')) {
        return '${_apiHost()}/media/${uri.path.substring('/storage/'.length)}';
      }
      if (_shouldRewriteHost(uri.host, api.host) || uri.scheme != api.scheme) {
        return _replaceHost(uri, _apiHost());
      }
      return value;
    }
    final base = _apiHost();
    final normalized = _normalizeMediaPath(value);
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
}

class _LabeledField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final IconData icon;
  final TextInputType? keyboardType;
  final String? Function(String?)? validator;
  final bool requiredField;

  const _LabeledField({
    required this.label,
    required this.controller,
    required this.icon,
    this.keyboardType,
    this.validator,
    this.requiredField = true,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      style: const TextStyle(fontSize: 16),
      validator: validator ??
          (value) {
            if (!requiredField) return null;
            if (value == null || value.trim().isEmpty) {
              return 'Enter $label';
            }
            return null;
          },
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon),
        filled: true,
        fillColor: AppTheme.bg,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(
            color: AppTheme.primary,
            width: 2,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(
            color: AppTheme.error,
            width: 1,
          ),
        ),
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  final String label;
  final String value;
  const _StatusRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    Color color;
    switch (value.toLowerCase()) {
      case 'verified':
        color = AppTheme.primary;
        break;
      case 'pending':
      case 'pending review':
        color = Colors.orange;
        break;
      default:
        color = AppTheme.muted;
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
