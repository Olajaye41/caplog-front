import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/models/menu_item.dart';
import 'package:image_picker/image_picker.dart';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:cached_network_image/cached_network_image.dart';
import '../api_config.dart';
import 'package:core/auth_store.dart';

class MenuItemFormScreen extends StatefulWidget {
  const MenuItemFormScreen({super.key});

  @override
  State<MenuItemFormScreen> createState() => _MenuItemFormScreenState();
}

class _MenuItemFormScreenState extends State<MenuItemFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameCtrl;
  late TextEditingController _descCtrl;
  late TextEditingController _priceCtrl;
  late TextEditingController _catCtrl;
  File? _imageFile;
  bool _loading = false;
  MenuItem? _existingItem;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController();
    _descCtrl = TextEditingController();
    _priceCtrl = TextEditingController();
    _catCtrl = TextEditingController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final args = ModalRoute.of(context)?.settings.arguments as MenuItem?;
    if (args != null && _existingItem == null) {
      _existingItem = args;
      _nameCtrl.text = args.name;
      _descCtrl.text = args.description ?? '';
      _priceCtrl.text = args.price.toString();
      _catCtrl.text = args.category ?? '';
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _priceCtrl.dispose();
    _catCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked != null) {
      setState(() => _imageFile = File(picked.path));
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _loading = true);
    try {
      final token = context.read<AuthStore>().token;
      if (token == null) return;

      final uri = Uri.parse('$apiBase${_existingItem == null ? '/merchant/menu' : '/merchant/menu/${_existingItem!.id}'}');
      final request = http.MultipartRequest(_existingItem == null ? 'POST' : 'POST', uri);
      
      if (_existingItem != null) {
        request.fields['_method'] = 'PUT';
      }

      request.headers['Authorization'] = 'Bearer $token';
      request.headers['Accept'] = 'application/json';
      
      request.fields['name'] = _nameCtrl.text;
      request.fields['description'] = _descCtrl.text;
      request.fields['price'] = _priceCtrl.text;
      request.fields['category'] = _catCtrl.text;
      request.fields['is_available'] = '1';

      if (_imageFile != null) {
        request.files.add(await http.MultipartFile.fromPath('image', _imageFile!.path));
      }

      final streamedRes = await request.send();
      final res = await http.Response.fromStream(streamedRes);

      if (res.statusCode == 200 || res.statusCode == 201) {
        if (!mounted) return;
        Navigator.pop(context);
      } else {
        throw Exception('Failed to save menu item: ${res.body}');
      }
    } catch (e) {
      debugPrint('Error saving item: $e');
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
            title: _existingItem == null ? 'Add Item' : 'Edit Item',
            subtitle: 'Fill in the details for your menu item',
            onBack: () => Navigator.pop(context),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 32, 24, 48),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SlideUpItem(
                      index: 0,
                      child: Center(
                        child: GestureDetector(
                          onTap: _pickImage,
                          child: Stack(
                            children: [
                              Container(
                                width: 140,
                                height: 140,
                                decoration: BoxDecoration(
                                  color: AppTheme.surfaceVariant,
                                  borderRadius: BorderRadius.circular(AppTheme.rLg),
                                  boxShadow: AppTheme.shadowSm,
                                ),
                                child: _imageFile != null 
                                  ? ClipRRect(borderRadius: BorderRadius.circular(AppTheme.rLg), child: Image.file(_imageFile!, fit: BoxFit.cover))
                                  : (_existingItem?.imageUrl != null 
                                    ? ClipRRect(borderRadius: BorderRadius.circular(AppTheme.rLg), child: CachedNetworkImage(imageUrl: _existingItem!.imageUrl!, fit: BoxFit.cover))
                                    : const Icon(Icons.add_a_photo_rounded, size: 40, color: AppTheme.muted)),
                              ),
                              Positioned(
                                right: 0,
                                bottom: 0,
                                child: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: const BoxDecoration(color: AppTheme.primary, shape: BoxShape.circle, boxShadow: AppTheme.shadowMd),
                                  child: const Icon(Icons.camera_alt_rounded, color: Colors.white, size: 18),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 40),
                    SlideUpItem(
                      index: 1,
                      child: TextFormField(
                        controller: _nameCtrl,
                        decoration: const InputDecoration(labelText: 'Item Name', prefixIcon: Icon(Icons.title_rounded)),
                        validator: (v) => (v == null || v.isEmpty) ? 'Required' : null,
                      ),
                    ),
                    const SizedBox(height: 16),
                    SlideUpItem(
                      index: 2,
                      child: TextFormField(
                        controller: _descCtrl,
                        decoration: const InputDecoration(labelText: 'Description', prefixIcon: Icon(Icons.description_rounded), alignLabelWithHint: true),
                        maxLines: 3,
                      ),
                    ),
                    const SizedBox(height: 16),
                    SlideUpItem(
                      index: 3,
                      child: Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _priceCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(labelText: 'Price', prefixIcon: Icon(Icons.payments_rounded)),
                              validator: (v) => (v == null || v.isEmpty) ? 'Required' : null,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: TextFormField(
                              controller: _catCtrl,
                              decoration: const InputDecoration(labelText: 'Category', prefixIcon: Icon(Icons.category_rounded)),
                              validator: (v) => (v == null || v.isEmpty) ? 'Required' : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 48),
                    SlideUpItem(
                      index: 4,
                      child: ElevatedButton(
                        onPressed: _loading ? null : _save,
                        child: _loading ? const CircularProgressIndicator(color: Colors.white) : const Text('Save Changes'),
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
