import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/user_message.dart';
import 'package:core/widgets/address_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:http/http.dart' as http;
import '../api_config.dart';
import '../providers/item_schema_provider.dart';
import '../widgets/business_category_picker.dart';

class MerchantBusinessInfoScreen extends StatefulWidget {
  const MerchantBusinessInfoScreen({super.key});

  @override
  State<MerchantBusinessInfoScreen> createState() =>
      _MerchantBusinessInfoScreenState();
}

class _MerchantBusinessInfoScreenState
    extends State<MerchantBusinessInfoScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _descCtrl = TextEditingController();

  List<int> _categoryIds = [];
  List<int> _initialCategoryIds = [];
  bool _isApproved = false;
  List<dynamic> _categories = [];
  bool _loading = true;
  bool _saving = false;
  double? _lat;
  double? _lng;

  File? _logoFile;
  File? _bannerFile;
  String? _logoUrl;
  String? _bannerUrl;

  @override
  void initState() {
    super.initState();
    _fetchData();
  }

  Future<void> _fetchData() async {
    try {
      final token = context.read<AuthStore>().token;
      final api = ApiClient(baseUrl: apiBase, authToken: token);

      // Fetch categories and profile in parallel
      final results = await Future.wait([
        api.get('/merchant-categories'),
        api.get('/merchant/profile'),
      ]);

      final catRes = results[0];
      final profileRes = results[1];
      final merchant = profileRes['merchant'];

      setState(() {
        _categories = catRes['categories'] ?? [];
        _nameCtrl.text = merchant['business_name'] ?? '';
        _addressCtrl.text = merchant['address'] ?? '';
        _phoneCtrl.text = merchant['phone'] ?? '';
        _descCtrl.text = merchant['description'] ?? '';
        _categoryIds = BusinessCategoryPicker.idsFromMerchant(merchant);
        _initialCategoryIds = List<int>.from(_categoryIds);
        _isApproved = merchant['approval_status'] == 'approved';
        _lat = merchant['lat'];
        _lng = merchant['lng'];
        _logoUrl = merchant['logo_url'];
        _bannerUrl = merchant['banner_url'];
        _loading = false;
      });
    } catch (e) {
      debugPrint('Error fetching data: $e');
      setState(() => _loading = false);
    }
  }

  Future<void> _pickImage(bool isLogo) async {
    final picker = ImagePicker();
    final picked =
        await picker.pickImage(source: ImageSource.gallery, imageQuality: 70);
    if (picked != null) {
      setState(() {
        if (isLogo) {
          _logoFile = File(picked.path);
        } else {
          _bannerFile = File(picked.path);
        }
      });
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _categoryIds.isEmpty) return;
    if (_lat == null || _lng == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select your business location on the map')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final token = context.read<AuthStore>().token;
      final api = ApiClient(baseUrl: apiBase, authToken: token);

      final hasFiles = _logoFile != null || _bannerFile != null;

      if (!hasFiles) {
        // No file uploads — JSON body reliably sends category arrays.
        await api.post('/merchant/onboarding/profile', {
          'business_name': _nameCtrl.text,
          'address': _addressCtrl.text,
          'phone': _phoneCtrl.text,
          'description': _descCtrl.text,
          'lat': _lat!,
          'lng': _lng!,
          'business_category_id': _categoryIds.first,
          'business_category_ids': _categoryIds,
        });
      } else {
        // File uploads present — fall back to multipart with PHP-style indexed keys.
        final fields = <String, String>{
          'business_name': _nameCtrl.text,
          'address': _addressCtrl.text,
          'phone': _phoneCtrl.text,
          'description': _descCtrl.text,
          'lat': _lat!.toString(),
          'lng': _lng!.toString(),
          'business_category_id': _categoryIds.first.toString(),
        };
        for (var i = 0; i < _categoryIds.length; i++) {
          fields['business_category_ids[$i]'] = _categoryIds[i].toString();
        }

        final files = <http.MultipartFile>[];
        if (_logoFile != null) {
          files.add(await http.MultipartFile.fromPath('logo', _logoFile!.path));
        }
        if (_bannerFile != null) {
          files.add(await http.MultipartFile.fromPath('banner', _bannerFile!.path));
        }

        await api.postMultipart('/merchant/onboarding/profile', fields, files: files);
      }

      if (!mounted) return;
      // Item rules follow the categories, so the item forms must not keep the old ones.
      if (token != null) context.read<ItemSchemaProvider?>()?.fetchSchema(token, forceRefresh: true);
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Business information updated')));
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(userMessage(e, fallback: 'Unable to save business info right now.'))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: Column(
        children: [
          PremiumHeader(
            title: 'Business Info',
            subtitle: 'Update your store identity and location',
            onBack: Navigator.canPop(context) ? () => Navigator.maybePop(context) : null,
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 680),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildImagePickers(),
                          const SizedBox(height: 32),
                          TextFormField(
                            controller: _nameCtrl,
                            decoration: const InputDecoration(
                                labelText: 'Business Name',
                                prefixIcon: Icon(Icons.storefront_rounded)),
                            validator: (v) =>
                                (v == null || v.isEmpty) ? 'Required' : null,
                          ),
                          const SizedBox(height: 16),
                          BusinessCategoryPicker(
                            categories: _categories,
                            selectedIds: _categoryIds,
                            initialIds: _initialCategoryIds,
                            warnOnRestrictedAdd: _isApproved,
                            onChanged: (ids) =>
                                setState(() => _categoryIds = ids),
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _addressCtrl,
                            readOnly: true,
                            onTap: () async {
                              final result = await AddressPicker.show(
                                context,
                                initialAddress: _addressCtrl.text,
                                initialLat: _lat,
                                initialLng: _lng,
                              );
                              if (result != null) {
                                setState(() {
                                  _addressCtrl.text = result.placeName;
                                  _lat = result.latitude;
                                  _lng = result.longitude;
                                });
                              }
                            },
                            decoration: const InputDecoration(
                              labelText: 'Business Address',
                              prefixIcon: Icon(Icons.location_on_outlined),
                              suffixIcon: Icon(Icons.map_outlined),
                            ),
                            validator: (v) =>
                                (v == null || v.isEmpty) ? 'Required' : null,
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _phoneCtrl,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                                labelText: 'Business Phone',
                                prefixIcon: Icon(Icons.phone_outlined)),
                            validator: (v) =>
                                (v == null || v.isEmpty) ? 'Required' : null,
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _descCtrl,
                            maxLines: 3,
                            decoration: const InputDecoration(
                                labelText: 'Store Description',
                                alignLabelWithHint: true),
                          ),
                          const SizedBox(height: 40),
                          ElevatedButton(
                            onPressed: _saving ? null : _submit,
                            child: _saving
                                ? const SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                        color: Colors.white, strokeWidth: 2))
                                : const Text('Save Changes'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
        ],
      ),
    );
  }

  Widget _buildImagePickers() {
    return Column(
      children: [
        // Banner Picker
        GestureDetector(
          onTap: () => _pickImage(false),
          child: Container(
            height: 140,
            width: double.infinity,
            decoration: BoxDecoration(
              color: AppTheme.surfaceVariant,
              borderRadius: BorderRadius.circular(16),
              image: _bannerFile != null
                  ? DecorationImage(
                      image: FileImage(_bannerFile!), fit: BoxFit.cover)
                  : (_bannerUrl != null
                      ? DecorationImage(
                          image: CachedNetworkImageProvider(_bannerUrl!),
                          fit: BoxFit.cover)
                      : null),
            ),
            child: _bannerFile == null && _bannerUrl == null
                ? const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.add_photo_alternate_rounded,
                          color: AppTheme.muted, size: 32),
                      SizedBox(height: 8),
                      Text('Add Store Banner',
                          style:
                              TextStyle(color: AppTheme.muted, fontSize: 12)),
                    ],
                  )
                : Align(
                    alignment: Alignment.topRight,
                    child: Container(
                      margin: const EdgeInsets.all(8),
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(
                          color: Colors.black45, shape: BoxShape.circle),
                      child: const Icon(Icons.edit_rounded,
                          color: Colors.white, size: 14),
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 16),
        // Logo Picker (Circular)
        GestureDetector(
          onTap: () => _pickImage(true),
          child: Stack(
            alignment: Alignment.bottomRight,
            children: [
              Container(
                width: 90,
                height: 90,
                decoration: BoxDecoration(
                  color: AppTheme.primarySoft,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 4),
                  boxShadow: AppTheme.shadowSm,
                  image: _logoFile != null
                      ? DecorationImage(
                          image: FileImage(_logoFile!), fit: BoxFit.cover)
                      : (_logoUrl != null
                          ? DecorationImage(
                              image: CachedNetworkImageProvider(_logoUrl!),
                              fit: BoxFit.cover)
                          : null),
                ),
                child: _logoFile == null && _logoUrl == null
                    ? const Icon(Icons.add_a_photo_rounded,
                        color: AppTheme.primary, size: 28)
                    : null,
              ),
              Container(
                padding: const EdgeInsets.all(6),
                decoration: const BoxDecoration(
                    color: AppTheme.primary, shape: BoxShape.circle),
                child: const Icon(Icons.edit_rounded,
                    color: Colors.white, size: 12),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
