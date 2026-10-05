import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/models/menu_item.dart';
import 'package:image_picker/image_picker.dart';
import 'package:core/models/menu_item_option.dart';
import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import '../api_config.dart';
import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import '../services/menu_item_saver.dart';
import '../providers/item_schema_provider.dart';
import '../widgets/option_groups_editor.dart';
import '../widgets/variant_stock_grid.dart';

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
  late TextEditingController _prepMinsCtrl;
  bool _requiresPrep = false;
  bool _schemaDefaultApplied = false;
  File? _imageFile;
  bool _loading = false;
  MenuItem? _existingItem;
  int? _selectedMerchantCategoryId;
  List<MenuItemOptionGroup> _groups = [];
  List<MenuItemVariant> _variants = [];
  Map<int, File> _pendingImages = {};
  bool _variantsHaveErrors = false;
  bool _trackStock = false;
  // null means inherit the merchant's acceptance setting.
  bool? _requiresAcceptance;
  bool? _initialRequiresAcceptance;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController();
    _descCtrl = TextEditingController();
    _priceCtrl = TextEditingController();
    _catCtrl = TextEditingController();
    _prepMinsCtrl = TextEditingController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _applySchemaDefault();
      _ensureSchemaLoaded();
    });
  }

  void _ensureSchemaLoaded() {
    if (!mounted) return;
    final provider = context.read<ItemSchemaProvider?>();
    if (provider == null || provider.schema != null) return;
    final token = context.read<AuthStore>().token;
    if (token != null) provider.fetchSchema(token);
  }

  void _applySchemaDefault() {
    if (_schemaDefaultApplied || !mounted) return;
    // Only set the default if we are creating a new item (no existing item to pre-fill from).
    if (_existingItem != null) return;
    final schema = context.read<ItemSchemaProvider?>()?.schema;
    if (schema != null) {
      setState(() {
        _requiresPrep = schema.requirePrepTime;
        _schemaDefaultApplied = true;
      });
    }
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
      _requiresPrep = args.requiresPrep;
      if (args.prepTimeMinutes > 0) {
        _prepMinsCtrl.text = args.prepTimeMinutes.toString();
      }
      _selectedMerchantCategoryId = args.merchantCategoryId;
      _groups = args.optionGroups;
      _variants = args.variants;
      _trackStock = args.trackStock;
      _requiresAcceptance = args.requiresAcceptance;
      _initialRequiresAcceptance = args.requiresAcceptance;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _priceCtrl.dispose();
    _catCtrl.dispose();
    _prepMinsCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked != null) {
      setState(() => _imageFile = File(picked.path));
    }
  }

  Map<String, String> _itemFields() {
    final fields = <String, String>{
      'name': _nameCtrl.text,
      'description': _descCtrl.text,
      'price': _priceCtrl.text,
      'category': _catCtrl.text,
      'is_available': '1',
      'requires_prep': _requiresPrep ? '1' : '0',
      'prep_time_minutes':
          _requiresPrep ? (_prepMinsCtrl.text.trim().isNotEmpty ? _prepMinsCtrl.text.trim() : '15') : '0',
    };
    if (_selectedMerchantCategoryId != null) {
      fields['merchant_category_id'] = _selectedMerchantCategoryId.toString();
    }
    MenuItemSaver.applyAcceptance(fields, _requiresAcceptance, _initialRequiresAcceptance);
    return fields;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_variantsHaveErrors) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Fix the variant stock and price errors first.')));
      return;
    }

    setState(() => _loading = true);
    try {
      final token = context.read<AuthStore>().token;
      if (token == null) return;

      await MenuItemSaver(ApiClient(baseUrl: apiBase, authToken: token)).save(
        existingId: _existingItem?.id,
        fields: _itemFields(),
        image: _imageFile,
        options: MenuItemOptions(
          groups: _groups,
          variants: _variants,
          trackStock: _trackStock,
          pendingImages: _pendingImages,
        ),
      );

      if (!mounted) return;
      Navigator.pop(context);
    } catch (e) {
      debugPrint('Error saving item: $e');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final schema = context.watch<ItemSchemaProvider?>()?.schemaForCategory(_selectedMerchantCategoryId);
    final axisGroups = _groups.where((g) => g.isVariantAxis).toList();
    final basePrice = double.tryParse(_priceCtrl.text) ?? 0;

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
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final priceField = TextFormField(
                            controller: _priceCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Price', prefixIcon: Icon(Icons.payments_rounded)),
                            validator: (v) => (v == null || v.isEmpty) ? 'Required' : null,
                          );
                          final catField = TextFormField(
                            controller: _catCtrl,
                            decoration: const InputDecoration(labelText: 'Category', prefixIcon: Icon(Icons.category_rounded)),
                            validator: (v) => (v == null || v.isEmpty) ? 'Required' : null,
                          );
                          if (constraints.maxWidth < 360) {
                            return Column(children: [
                              priceField,
                              const SizedBox(height: 16),
                              catField,
                            ]);
                          }
                          return Row(children: [
                            Expanded(child: priceField),
                            const SizedBox(width: 16),
                            Expanded(child: catField),
                          ]);
                        },
                      ),
                    ),
                    const SizedBox(height: 16),
                    SlideUpItem(
                      index: 4,
                      child: _MerchantCategoryPicker(
                        selectedId: _selectedMerchantCategoryId,
                        onChanged: (id) => setState(() => _selectedMerchantCategoryId = id),
                      ),
                    ),
                    const SizedBox(height: 16),
                    SlideUpItem(
                      index: 5,
                      child: Container(
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceVariant,
                          borderRadius: BorderRadius.circular(AppTheme.rMd),
                        ),
                        child: Column(
                          children: [
                            SwitchListTile.adaptive(
                              value: _requiresPrep,
                              onChanged: (v) => setState(() => _requiresPrep = v),
                              activeTrackColor: AppTheme.primary,
                              title: const Text('Requires Prep Time',
                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                              subtitle: Text(
                                _requiresPrep
                                    ? 'Kitchen needs time to prepare this item'
                                    : 'Ready immediately — no kitchen prep',
                                style: TextStyle(fontSize: 12, color: AppTheme.muted),
                              ),
                              secondary: Icon(
                                _requiresPrep ? Icons.timer_outlined : Icons.bolt_rounded,
                                color: _requiresPrep ? AppTheme.primary : AppTheme.success,
                              ),
                            ),
                            if (_requiresPrep) ...[
                              const Divider(height: 1),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('Prep time (minutes)',
                                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        SizedBox(
                                          width: 70,
                                          child: TextFormField(
                                            controller: _prepMinsCtrl,
                                            keyboardType: TextInputType.number,
                                            textAlign: TextAlign.center,
                                            decoration: InputDecoration(
                                              isDense: true,
                                              contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                                              hintText: '15',
                                              border: OutlineInputBorder(
                                                borderRadius: BorderRadius.circular(AppTheme.rSm),
                                              ),
                                            ),
                                            validator: (v) {
                                              if (!_requiresPrep) return null;
                                              final trimmed = v?.trim() ?? '';
                                              if (trimmed.isEmpty) return null;
                                              final n = int.tryParse(trimmed);
                                              if (n == null || n <= 0) return 'Invalid';
                                              return null;
                                            },
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Wrap(
                                            spacing: 4,
                                            children: [10, 15, 20, 30].map((m) => InkWell(
                                              onTap: () => setState(() => _prepMinsCtrl.text = m.toString()),
                                              borderRadius: BorderRadius.circular(4),
                                              child: Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                                decoration: BoxDecoration(
                                                  color: _prepMinsCtrl.text == m.toString()
                                                      ? AppTheme.primarySoft
                                                      : AppTheme.surface,
                                                  borderRadius: BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  '${m}m',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: _prepMinsCtrl.text == m.toString()
                                                        ? FontWeight.w700
                                                        : FontWeight.w400,
                                                    color: _prepMinsCtrl.text == m.toString()
                                                        ? AppTheme.primary
                                                        : AppTheme.text,
                                                  ),
                                                ),
                                              ),
                                            )).toList(),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    SlideUpItem(
                      index: 6,
                      child: Container(
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceVariant,
                          borderRadius: BorderRadius.circular(AppTheme.rMd),
                        ),
                        child: SwitchListTile.adaptive(
                          value: _requiresAcceptance == true,
                          onChanged: (v) => setState(() => _requiresAcceptance = v ? true : null),
                          activeTrackColor: AppTheme.primary,
                          title: const Text('Require order acceptance',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                          subtitle: Text(
                            _requiresAcceptance == true
                                ? 'Orders with this item must be accepted before preparing'
                                : 'Follows your merchant acceptance setting',
                            style: TextStyle(fontSize: 12, color: AppTheme.muted),
                          ),
                          secondary: Icon(
                            Icons.how_to_reg_outlined,
                            color: _requiresAcceptance == true ? AppTheme.primary : AppTheme.muted,
                          ),
                        ),
                      ),
                    ),
                    if (schema?.optionsEnabled ?? true) ...[
                      const SizedBox(height: 16),
                      SlideUpItem(
                        index: 7,
                        child: OptionGroupsEditor(
                          initialGroups: _groups,
                          schema: schema,
                          initialPendingImages: _pendingImages,
                          onGroupsChanged: (g) => setState(() => _groups = g),
                          onPendingImagesChanged: (m) => _pendingImages = m,
                        ),
                      ),
                    ],
                    if (schema?.variantStock != 'off') ...[
                      const SizedBox(height: 16),
                      SlideUpItem(
                        index: 8,
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceVariant,
                            borderRadius: BorderRadius.circular(AppTheme.rMd),
                          ),
                          child: SwitchListTile.adaptive(
                            value: _trackStock,
                            onChanged: (v) => setState(() => _trackStock = v),
                            activeTrackColor: AppTheme.primary,
                            title: const Text('Track stock',
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                            subtitle: Text(
                              _trackStock
                                  ? 'Stock is counted for each variant'
                                  : 'Stock is not counted for this item',
                              style: TextStyle(fontSize: 12, color: AppTheme.muted),
                            ),
                            secondary: Icon(
                              Icons.inventory_2_outlined,
                              color: _trackStock ? AppTheme.primary : AppTheme.muted,
                            ),
                          ),
                        ),
                      ),
                    ],
                    if (axisGroups.isNotEmpty && schema?.variantStock != 'off') ...[
                      const SizedBox(height: 16),
                      SlideUpItem(
                        index: 9,
                        child: VariantStockGrid(
                          axisGroups: axisGroups,
                          existingVariants: _variants,
                          basePrice: basePrice,
                          schema: schema,
                          trackStock: _trackStock,
                          onVariantsChanged: (v, hasErrors) => setState(() {
                            _variants = v;
                            _variantsHaveErrors = hasErrors;
                          }),
                        ),
                      ),
                    ],
                    const SizedBox(height: 48),
                    SlideUpItem(
                      index: 10,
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

class _MerchantCategoryPicker extends StatelessWidget {
  final int? selectedId;
  final ValueChanged<int?> onChanged;

  const _MerchantCategoryPicker({required this.selectedId, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ItemSchemaProvider?>();
    final cats = provider?.categories ?? [];

    if (cats.length <= 1) return const SizedBox.shrink();

    return DropdownButtonFormField<int?>(
      value: selectedId,
      decoration: const InputDecoration(
        labelText: 'Item Category',
        prefixIcon: Icon(Icons.storefront_outlined),
        helperText: 'Override which shop category this item belongs to.',
      ),
      items: [
        const DropdownMenuItem<int?>(
          value: null,
          child: Text('Primary category (default)'),
        ),
        ...cats.map(
          (c) => DropdownMenuItem<int?>(
            value: c.id,
            child: Text(c.isPrimary ? '${c.name} (primary)' : c.name),
          ),
        ),
      ],
      onChanged: onChanged,
    );
  }
}
