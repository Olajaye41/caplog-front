import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/widgets/address_picker.dart';
import '../api_config.dart';

class MerchantOnboardingProfileScreen extends StatefulWidget {
  const MerchantOnboardingProfileScreen({super.key});

  @override
  State<MerchantOnboardingProfileScreen> createState() => _MerchantOnboardingProfileScreenState();
}

class _MerchantOnboardingProfileScreenState extends State<MerchantOnboardingProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  int? _categoryId;
  List<dynamic> _categories = [];
  bool _loading = false;
  bool _fetchingCategories = true;
  double? _lat;
  double? _lng;

  @override
  void initState() {
    super.initState();
    _fetchCategories();
  }

  Future<void> _fetchCategories() async {
    try {
      final token = context.read<AuthStore>().token;
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      final response = await api.get('/merchants?lat=6.5244&lng=3.3792');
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
    if (!_formKey.currentState!.validate() || _categoryId == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please select a category')));
      return;
    }

    setState(() => _loading = true);
    try {
      final token = context.read<AuthStore>().token;
      final api = ApiClient(baseUrl: apiBase, authToken: token);
      await api.post('/merchant/onboarding/profile', {
        'business_name': _nameCtrl.text,
        'business_category_id': _categoryId,
        'address': _addressCtrl.text,
        'phone': _phoneCtrl.text,
        'description': _descCtrl.text,
        'lat': _lat ?? 6.5244,
        'lng': _lng ?? 3.3792,
      });
      if (!mounted) return;
      Navigator.pushNamed(context, '/onboarding/bank');
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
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
            onBack: () => Navigator.pop(context),
          ),
          Expanded(
            child: _fetchingCategories 
              ? Center(child: ShimmerLoader(height: 300))
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SlideUpItem(
                          index: 0,
                          child: TextFormField(
                            controller: _nameCtrl,
                            decoration: const InputDecoration(labelText: 'Business Name', prefixIcon: Icon(Icons.storefront_rounded)),
                            validator: (v) => (v == null || v.isEmpty) ? 'Required' : null,
                          ),
                        ),
                        const SizedBox(height: 16),
                        SlideUpItem(
                          index: 1,
                          child: DropdownButtonFormField<int>(
                            value: _categoryId,
                            items: _categories.map((c) => DropdownMenuItem<int>(
                              value: c['id'], 
                              child: Text(c['name'])
                            )).toList(),
                            onChanged: (v) => setState(() => _categoryId = v),
                            decoration: const InputDecoration(labelText: 'Business Category', prefixIcon: Icon(Icons.category_outlined)),
                            validator: (v) => v == null ? 'Required' : null,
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
                            validator: (v) => (v == null || v.isEmpty) ? 'Required' : null,
                          ),
                        ),
                        const SizedBox(height: 16),
                        SlideUpItem(
                          index: 3,
                          child: TextFormField(
                            controller: _phoneCtrl,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(labelText: 'Business Phone', prefixIcon: Icon(Icons.phone_outlined)),
                            validator: (v) => (v == null || v.isEmpty) ? 'Required' : null,
                          ),
                        ),
                        const SizedBox(height: 16),
                        SlideUpItem(
                          index: 4,
                          child: TextFormField(
                            controller: _descCtrl,
                            maxLines: 3,
                            decoration: const InputDecoration(labelText: 'Short Description', alignLabelWithHint: true),
                          ),
                        ),
                        const SizedBox(height: 48),
                        SlideUpItem(
                          index: 5,
                          child: ElevatedButton(
                            onPressed: _loading ? null : _submit,
                            child: _loading ? const CircularProgressIndicator(color: Colors.white) : const Text('Continue'),
                          ),
                        ),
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
