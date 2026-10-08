import 'dart:convert';
import 'dart:typed_data';

import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/theme.dart';
import 'package:core/utils/error_message.dart';
import 'package:core/utils/safe_map.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:http/http.dart' as http;

import '../api_config.dart';
import 'package:core/ui_primitives.dart';

class PassengerEditProfileScreen extends StatefulWidget {
  const PassengerEditProfileScreen({super.key});

  @override
  State<PassengerEditProfileScreen> createState() =>
      _PassengerEditProfileScreenState();
}

class _PassengerEditProfileScreenState
    extends State<PassengerEditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _firstNameCtrl = TextEditingController();
  final _lastNameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  // A WhatsApp-created account still has a placeholder email and a password sent over chat;
  // it is secured by choosing a real email and a password of one's own.
  bool _unclaimed = false;
  // The password is still the one sent over WhatsApp; false once they reset it themselves.
  bool _needsPassword = false;
  bool _saving = false;
  bool _uploadingPhoto = false;
  XFile? _avatarFile;
  Uint8List? _avatarBytes;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _populateFields());
  }

  void _populateFields() {
    final user = context.read<AuthStore>().user ?? {};
    final profile = safeMap(user['profile']);
    final fullName =
        profile['full_name']?.toString() ?? user['name']?.toString() ?? '';
    final names = fullName.trim().split(' ');
    _firstNameCtrl.text = names.isNotEmpty ? names.first : '';
    _lastNameCtrl.text = names.length > 1 ? names.sublist(1).join(' ') : '';
    final email = (user['email'] ?? '').toString();
    _unclaimed = email.endsWith('@whatsapp.caplogdeliveries.com');
    _needsPassword = _unclaimed && user['needs_password'] != false;
    _emailCtrl.text = _unclaimed ? '' : email;
    _phoneCtrl.text = (profile['phone'] ?? '').toString();
    _addressCtrl.text = (profile['home_address'] ?? '').toString();
  }

  @override
  void dispose() {
    _firstNameCtrl.dispose();
    _lastNameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final auth = context.read<AuthStore>();
    final token = auth.token;
    if (token == null) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please login to update profile.')),
      );
      return;
    }
    bool photoUploadFailed = false;
    try {
      if (_avatarFile != null) {
        try {
          await _submitMultipart(token);
        } catch (_) {
          photoUploadFailed = true;
          rethrow;
        }
        await auth.refreshProfile(baseUrl: apiBase);
      } else {
        final api = ApiClient(baseUrl: apiBase, authToken: token);
        final res = await api.post('/profile', {
          'first_name': _firstNameCtrl.text.trim(),
          'last_name': _lastNameCtrl.text.trim(),
          'email': _emailCtrl.text.trim(),
          'phone': _phoneCtrl.text.trim(),
          'home_address': _addressCtrl.text.trim(),
          if (_needsPassword) 'password': _passwordCtrl.text,
        });
        if (res is Map && res['user'] is Map) {
          auth.loginWithToken(token, safeMap(res['user']));
        } else {
          await auth.refreshProfile(baseUrl: apiBase);
        }
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile updated')),
      );
      // Reached normally (from settings/menu), there's a screen underneath to pop back to. But
      // the forced post-OTP onboarding flow for WhatsApp-bot accounts clears the nav stack down
      // to just this screen before pushing it, so there's nothing left to pop to — go home
      // instead of stranding the user here.
      if (Navigator.canPop(context)) {
        Navigator.pop(context);
      } else {
        Navigator.pushNamedAndRemoveUntil(context, '/home', (route) => false);
      }
    } catch (err) {
      if (!mounted) return;
      if (!photoUploadFailed) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(userMessage(err, fallback: 'Unable to update profile right now.'))),
        );
      }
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
    if (!mounted) return;
    setState(() {
      _avatarFile = picked;
      _avatarBytes = bytes;
    });
  }

  Future<void> _submitMultipart(String token) async {
    setState(() => _uploadingPhoto = true);
    try {
      final uri = Uri.parse('$apiBase/profile');
      final request = http.MultipartRequest('POST', uri)
        ..headers['Accept'] = 'application/json'
        ..headers['Authorization'] = 'Bearer $token';
      request.fields.addAll({
        'first_name': _firstNameCtrl.text.trim(),
        'last_name': _lastNameCtrl.text.trim(),
        'email': _emailCtrl.text.trim(),
        'phone': _phoneCtrl.text.trim(),
        'home_address': _addressCtrl.text.trim(),
        if (_needsPassword) 'password': _passwordCtrl.text,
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
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(userMessage(err, fallback: 'Unable to update photo right now.'))),
        );
      }
      rethrow;
    } finally {
      if (mounted) setState(() => _uploadingPhoto = false);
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
    final fullName =
        profile['full_name']?.toString() ?? user['name']?.toString() ?? '';
    final avatarUrl = _resolveAvatarUrl({...user, ...profile});
    final ImageProvider? avatarImage;
    if (_avatarBytes != null) {
      avatarImage = MemoryImage(_avatarBytes!);
    } else if (avatarUrl != null) {
      avatarImage = NetworkImage(avatarUrl);
    } else {
      avatarImage = null;
    }

    return ResponsiveScaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
              children: [
                const _Header(title: 'Edit Profile'),
                const SizedBox(height: 24),
            Column(
              children: [
                GestureDetector(
                  onTap: _uploadingPhoto ? null : _pickAvatar,
                  child: Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      CircleAvatar(
                        radius: 46,
                        backgroundColor:
                            AppTheme.primary.withValues(alpha: 0.15),
                        backgroundImage: avatarImage,
                        child: avatarImage == null
                            ? Text(
                                fullName.isNotEmpty
                                    ? fullName[0].toUpperCase()
                                    : '?',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 32,
                                  color: AppTheme.primary,
                                ),
                              )
                            : null,
                      ),
                      if (_uploadingPhoto)
                        const Positioned.fill(
                          child: Center(
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      SurfaceCard(
                        padding: const EdgeInsets.all(6),
                        radius: 12,
                        child: const Icon(
                          Icons.camera_alt_outlined,
                          size: 16,
                          color: AppTheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  _uploadingPhoto
                      ? 'Uploading photo...'
                      : 'Tap to change photo',
                  style: const TextStyle(color: AppTheme.muted),
                ),
              ],
            ),
            const SizedBox(height: 24),
            if (_unclaimed) ...[
              SurfaceCard(
                padding: const EdgeInsets.all(16),
                child: Text(
                  _needsPassword
                      ? 'Secure your account: add your email and choose your own password. '
                          'The password we sent on WhatsApp will stop working.'
                      : 'Secure your account: add your email so you can recover it later.',
                ),
              ),
              const SizedBox(height: 16),
            ],
            SurfaceCard(
              padding: const EdgeInsets.all(20),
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
                        if (value == null || value.isEmpty) {
                          return 'Enter your email';
                        }
                        if (!value.contains('@')) {
                          return 'Enter a valid email';
                        }
                        return null;
                      },
                    ),
                    if (_needsPassword) ...[
                      const SizedBox(height: 16),
                      _LabeledField(
                        label: 'New Password',
                        controller: _passwordCtrl,
                        icon: Icons.lock_outline,
                        obscureText: true,
                        validator: (value) => (value == null || value.length < 8)
                            ? 'Use at least 8 characters'
                            : null,
                      ),
                    ],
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
                'Delete Account',
                style: TextStyle(color: Colors.redAccent),
              ),
            ),
          ],
        ),
      ),
    ),
  ),
);
  }

  Future<void> _deleteAccount() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Account?'),
        content: const Text(
          'This action is permanent and will erase all your personal data, trip history, and wallet information from our servers.',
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
      Navigator.pushNamedAndRemoveUntil(context, '/login', (route) => false);
    } catch (err) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(userMessage(err, fallback: 'Unable to delete account right now.'))),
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
      if (_shouldRewriteHost(uri.host, api.host) || uri.scheme != api.scheme) {
        return _replaceHost(uri, _apiHost());
      }
      if (uri.path.startsWith('/storage/')) {
        return '${_apiHost()}/media/${uri.path.substring('/storage/'.length)}';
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

class _Header extends StatelessWidget {
  final String title;
  const _Header({required this.title});

  @override
  Widget build(BuildContext context) {
    return Container(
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
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          if (Navigator.canPop(context))
            IconButton(
              onPressed: () => Navigator.maybePop(context),
              icon: const Icon(Icons.arrow_back_ios_new),
              color: Colors.white,
            ),
          if (Navigator.canPop(context)) const SizedBox(width: 8),
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 20,
            ),
          ),
        ],
      ),
    );
  }
}

class _LabeledField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final IconData icon;
  final TextInputType? keyboardType;
  final bool obscureText;
  final String? Function(String?)? validator;

  const _LabeledField({
    required this.label,
    required this.controller,
    required this.icon,
    this.keyboardType,
    this.obscureText = false,
    this.validator,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboardType,
      obscureText: obscureText,
      style: const TextStyle(fontSize: 16),
      validator: validator ??
          (value) {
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
