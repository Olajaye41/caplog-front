import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/user_message.dart';
import 'package:core/widgets/address_picker.dart';
import '../api_config.dart';
import '../providers/item_schema_provider.dart';
import '../widgets/business_category_picker.dart';

class MerchantOnboardingProfileScreen extends StatefulWidget {
  const MerchantOnboardingProfileScreen({super.key});

  @override
  State<MerchantOnboardingProfileScreen> createState() =>
      _MerchantOnboardingProfileScreenState();
}

class _MerchantOnboardingProfileScreenState
    extends State<MerchantOnboardingProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  List<int> _categoryIds = [];
  List<dynamic> _categories = [];
  bool _loading = false;
  bool _fetchingCategories = true;
  double? _lat;
  double? _lng;
  bool _isRejected = false;
  String? _rejectionReason;

  @override
  void initState() {
    super.initState();
    _fetchCategories();
    _prefillFromExistingMerchant();
  }

  void _prefillFromExistingMerchant() {
    final user = context.read<AuthStore>().user;
    final merchant = user?['merchant'];
    if (merchant is Map) {
      if (merchant['business_name'] != null) {
        _nameCtrl.text = merchant['business_name'].toString();
      }
      if (merchant['address'] != null) {
        _addressCtrl.text = merchant['address'].toString();
      }
      if (merchant['phone'] != null) {
        _phoneCtrl.text = merchant['phone'].toString();
      }
      if (merchant['description'] != null) {
        _descCtrl.text = merchant['description'].toString();
      }
      _categoryIds = BusinessCategoryPicker.idsFromMerchant(merchant);
      if (merchant['lat'] != null) {
        _lat = (merchant['lat'] as num?)?.toDouble();
      }
      if (merchant['lng'] != null) {
        _lng = (merchant['lng'] as num?)?.toDouble();
      }
      if (merchant['approval_status'] == 'rejected') {
        _isRejected = true;
        _rejectionReason = merchant['rejection_reason']?.toString();
      }
    }
  }

  Future<void> _fetchCategories() async {
    try {
      final token = context.read<AuthStore>().token;
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      final response = await api.get('/merchant-categories');
      setState(() {
        _categories = response['categories'] ?? [];
        _fetchingCategories = false;
      });
    } catch (e) {
      debugPrint('Error fetching categories: $e');
      setState(() => _fetchingCategories = false);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _categoryIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please select a category')));
      return;
    }
    if (_lat == null || _lng == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Please select your business location on the map')),
      );
      return;
    }

    setState(() => _loading = true);
    try {
      final token = context.read<AuthStore>().token;
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      await api.post('/merchant/onboarding/profile', {
        'business_name': _nameCtrl.text,
        'business_category_id': _categoryIds.first,
        'business_category_ids': _categoryIds,
        'address': _addressCtrl.text,
        'phone': _phoneCtrl.text,
        'description': _descCtrl.text,
        'lat': _lat!,
        'lng': _lng!,
      });
      if (!mounted) return;
      if (token != null) context.read<ItemSchemaProvider?>()?.fetchSchema(token, forceRefresh: true);
      Navigator.pushNamed(context, '/onboarding/bank');
    } catch (e) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(userMessage(e, fallback: 'Unable to update profile right now.'))));
    } finally {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: Column(
        children: [
          PremiumHeader(
            title: 'Business Profile',
            subtitle: 'Tell us about your business to get started',
            onBack: Navigator.canPop(context) ? () => Navigator.maybePop(context) : null,
          ),
          Expanded(
            child: _fetchingCategories
                ? const Center(child: ShimmerLoader(height: 300))
                : SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 680),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_isRejected)
                            Container(
                              margin: const EdgeInsets.only(bottom: 24),
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: AppTheme.error.withValues(alpha: 0.1),
                                borderRadius:
                                    BorderRadius.circular(AppTheme.rMd),
                                border: Border.all(
                                    color:
                                        AppTheme.error.withValues(alpha: 0.3)),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(Icons.error_outline_rounded,
                                      color: AppTheme.error, size: 24),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Application Update Required',
                                          style: GoogleFonts.inter(
                                              fontWeight: FontWeight.w700,
                                              color: AppTheme.error,
                                              fontSize: 14),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          _rejectionReason != null &&
                                                  _rejectionReason!.isNotEmpty
                                              ? 'Your previous submission was declined: "$_rejectionReason". Please review and update your business details below.'
                                              : 'Your previous application was not approved. Please review and update your business details before resubmitting.',
                                          style: const TextStyle(
                                              color: AppTheme.text,
                                              fontSize: 13,
                                              height: 1.4),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          SlideUpItem(
                            index: 0,
                            child: TextFormField(
                              controller: _nameCtrl,
                              decoration: const InputDecoration(
                                  labelText: 'Business Name',
                                  prefixIcon: Icon(Icons.storefront_rounded)),
                              validator: (v) =>
                                  (v == null || v.isEmpty) ? 'Required' : null,
                            ),
                          ),
                          const SizedBox(height: 16),
                          SlideUpItem(
                            index: 1,
                            child: BusinessCategoryPicker(
                              categories: _categories,
                              selectedIds: _categoryIds,
                              onChanged: (ids) =>
                                  setState(() => _categoryIds = ids),
                            ),
                          ),
                          const SizedBox(height: 16),
                          SlideUpItem(
                            index: 2,
                            child: TextFormField(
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
                          ),
                          const SizedBox(height: 16),
                          SlideUpItem(
                            index: 3,
                            child: TextFormField(
                              controller: _phoneCtrl,
                              keyboardType: TextInputType.phone,
                              decoration: const InputDecoration(
                                  labelText: 'Business Phone',
                                  prefixIcon: Icon(Icons.phone_outlined)),
                              validator: (v) =>
                                  (v == null || v.isEmpty) ? 'Required' : null,
                            ),
                          ),
                          const SizedBox(height: 16),
                          SlideUpItem(
                            index: 4,
                            child: TextFormField(
                              controller: _descCtrl,
                              maxLines: 3,
                              decoration: const InputDecoration(
                                  labelText: 'Short Description',
                                  alignLabelWithHint: true),
                            ),
                          ),
                          const SizedBox(height: 48),
                          SlideUpItem(
                            index: 5,
                            child: ElevatedButton(
                              onPressed: _loading ? null : _submit,
                              child: _loading
                                  ? const CircularProgressIndicator(
                                      color: Colors.white)
                                  : const Text('Continue'),
                            ),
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
}
