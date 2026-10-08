import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/models/menu_item.dart';
import 'package:image_picker/image_picker.dart';
import 'package:core/models/menu_item_option.dart';
import 'package:core/models/item_schema.dart';
import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import '../api_config.dart';
import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/user_message.dart';
import '../services/menu_item_saver.dart';
import '../utils/field_text.dart';
import '../providers/item_schema_provider.dart';
import '../widgets/option_groups_editor.dart';
import '../widgets/variant_stock_grid.dart';

class MenuItemFormScreen extends StatefulWidget {
  /// Injectable for testing. Production code leaves this null and the screen
  /// builds its own client from the AuthStore token.
  final ApiClient? apiClient;

  const MenuItemFormScreen({super.key, this.apiClient});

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
  late TextEditingController _stockCtrl;
  bool _requiresPrep = false;
  bool _requiresPrescription = false;
  bool _schemaDefaultApplied = false;
  File? _imageFile;
  bool _loading = false;
  MenuItem? _existingItem;
  // Set when a save created the item but failed afterwards, so a retry updates it instead.
  int? _savedItemId;
  int? _selectedMerchantCategoryId;
  List<MenuItemOptionGroup> _groups = [];
  List<MenuItemVariant> _variants = [];
  Map<int, File> _pendingImages = {};
  bool _variantsHaveErrors = false;
  bool _trackStock = false;
  // null means inherit the merchant's acceptance setting.
  bool? _requiresAcceptance;
  bool? _initialRequiresAcceptance;
  final Map<String, TextEditingController> _attrCtrls = {};

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController();
    _descCtrl = TextEditingController();
    _priceCtrl = TextEditingController();
    _catCtrl = TextEditingController();
    _prepMinsCtrl = TextEditingController();
    _stockCtrl = TextEditingController();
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
    if (token != null) provider.fetchSchema(token).then((_) => _applySchemaDefault());
  }

  void _applySchemaDefault() {
    if (_schemaDefaultApplied || !mounted) return;
    // Only set the default if we are creating a new item (no existing item to pre-fill from).
    if (_existingItem != null) return;
    final schema = context.read<ItemSchemaProvider?>()?.schema;
    if (schema != null) {
      setState(() {
        _requiresPrep = schema.requirePrepTime;
        // Stock is tracked by default wherever the category has stock at all.
        _trackStock = schema.variantStock != 'off';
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
      _priceCtrl.text = priceFieldText(args.price);
      _catCtrl.text = args.category ?? '';
      _requiresPrep = args.requiresPrep;
      _requiresPrescription = args.requiresPrescription;
      if (args.prepTimeMinutes > 0) {
        _prepMinsCtrl.text = args.prepTimeMinutes.toString();
      }
      _selectedMerchantCategoryId = args.merchantCategoryId;
      _groups = args.optionGroups;
      _variants = args.variants;
      _trackStock = args.trackStock;
      _stockCtrl.text = args.stockQuantity?.toString() ?? '';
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
    _stockCtrl.dispose();
    for (final c in _attrCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _ensureAttrControllers(List<SchemaAttribute> attrs) {
    for (final attr in attrs) {
      if (!_attrCtrls.containsKey(attr.key)) {
        final existing = _existingItem?.metadata?['attributes'];
        final prefill = existing is Map ? (existing[attr.key]?.toString() ?? '') : '';
        _attrCtrls[attr.key] = TextEditingController(text: prefill);
      }
    }
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(source: ImageSource.gallery);
    if (picked != null) {
      setState(() => _imageFile = File(picked.path));
    }
  }

  /// Whether the selected category needs a stock count for every combination. Those items always
  /// track stock, so the switch is locked on.
  bool get _stockRequired =>
      context.read<ItemSchemaProvider?>()?.schemaForCategory(_selectedMerchantCategoryId)?.variantStock == 'required';

  bool get _tracksStock => _trackStock || _stockRequired;

  /// Whether the selected category handles prescriptions. Only then can the merchant set the flag.
  bool get _prescriptionAllowed =>
      context.read<ItemSchemaProvider?>()?.schemaForCategory(_selectedMerchantCategoryId)?.prescriptionFlag ?? false;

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
    } else if (_existingItem?.merchantCategoryId != null) {
      // An empty value moves the item back to the primary category.
      fields['merchant_category_id'] = '';
    }
    MenuItemSaver.applyAcceptance(fields, _requiresAcceptance, _initialRequiresAcceptance);
    if (_prescriptionAllowed) {
      fields['metadata[requires_prescription]'] = _requiresPrescription ? '1' : '0';
    }
    for (final entry in _attrCtrls.entries) {
      final val = entry.value.text.trim();
      // Editing sends cleared values too, so the server clears the attribute instead of keeping it.
      if (val.isNotEmpty || _existingItem != null) fields['metadata[attributes][${entry.key}]'] = val;
    }
    return fields;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) {
      // Surface required-attribute errors that may be out of view.
      final schema = context.read<ItemSchemaProvider?>()?.schemaForCategory(_selectedMerchantCategoryId);
      final missing = (schema?.attributes ?? [])
          .where((a) => a.required && (_attrCtrls[a.key]?.text.trim().isEmpty ?? true))
          .map((a) => a.label)
          .toList();
      if (missing.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${missing.join(', ')} is required')),
        );
      }
      return;
    }
    if (_tracksStock && !_groups.any((g) => g.isVariantAxis) && int.tryParse(_stockCtrl.text.trim()) == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter the stock quantity for this item.')));
      return;
    }
    if (_variantsHaveErrors) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Enter a stock count for every combination, or turn off Track stock.')));
      return;
    }
    final price = double.tryParse(_priceCtrl.text.trim());
    if (price == null || price <= 0) {
      _showError('Enter a price above 0.');
      return;
    }
    final schema = context.read<ItemSchemaProvider?>()?.schemaForCategory(_selectedMerchantCategoryId);
    if (schema?.requireItemImage == true && _imageFile == null && _existingItem?.imageUrl == null) {
      _showError('This category needs an item photo.');
      return;
    }
    if (_groups.any((g) => g.name.trim().isEmpty || g.options.any((o) => o.name.trim().isEmpty))) {
      _showError('Every option group and option needs a name.');
      return;
    }
    final tooFew = _groups.where((g) => g.minSelect > g.options.length).toList();
    if (tooFew.isNotEmpty) {
      _showError('Add more options to "${tooFew.first.name}", or lower its minimum choices.');
      return;
    }

    setState(() => _loading = true);
    try {
      final token = context.read<AuthStore>().token;
      if (token == null && widget.apiClient == null) return;

      final api = widget.apiClient ?? ApiClient(baseUrl: apiBase, authToken: token);
      final itemId = await MenuItemSaver(api).save(
        existingId: _existingItem?.id ?? _savedItemId,
        fields: _itemFields(),
        image: _imageFile,
        options: MenuItemOptions(
          groups: _groups,
          variants: _variants,
          trackStock: _tracksStock,
          stockQuantity: int.tryParse(_stockCtrl.text.trim()),
          initialStockQuantity: _existingItem?.stockQuantity,
          initialVariantStock: {
            for (final v in _existingItem?.variants ?? const <MenuItemVariant>[]) v.id: v.stockQuantity,
          },
          pendingImages: _pendingImages,
        ),
      );
      _savedItemId = itemId;

      if (!mounted) return;
      Navigator.pop(context);
    } on MenuItemSaveIncomplete catch (e) {
      debugPrint('Item saved but options failed: ${e.cause}');
      _savedItemId = e.itemId;
      _showError('The item was saved, but its options were not: '
          '${userMessage(e.cause, fallback: 'unknown error')}. Fix them and tap Save again.');
    } catch (e) {
      debugPrint('Error saving item: $e');
      _showError(userMessage(e, fallback: 'Unable to save this item right now.'));
    } finally {
      setState(() => _loading = false);
    }
  }

  /// Deleting archives the item, so it stays recoverable from the Archived filter.
  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this item?'),
        content: Text('"${_existingItem!.name}" will be removed from your menu. '
            'You can restore it from Archived.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: AppTheme.error)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _loading = true);
    try {
      final token = context.read<AuthStore>().token;
      final api = widget.apiClient ?? ApiClient(baseUrl: apiBase, authToken: token);
      await api.delete('/merchant/menu/${_existingItem!.id}');
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      _showError(userMessage(e, fallback: 'Unable to delete this item right now.'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: AppTheme.error),
    );
  }

  @override
  Widget build(BuildContext context) {
    final schemaProvider = context.watch<ItemSchemaProvider?>();
    final schemaLoading = schemaProvider?.isLoading ?? false;
    final schema = schemaProvider?.schemaForCategory(_selectedMerchantCategoryId);
    final attrs = schema?.attributes ?? const <SchemaAttribute>[];
    _ensureAttrControllers(attrs);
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
                                style: const TextStyle(fontSize: 12, color: AppTheme.muted),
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
                            style: const TextStyle(fontSize: 12, color: AppTheme.muted),
                          ),
                          secondary: Icon(
                            Icons.how_to_reg_outlined,
                            color: _requiresAcceptance == true ? AppTheme.primary : AppTheme.muted,
                          ),
                        ),
                      ),
                    ),
                    if (schema?.prescriptionFlag == true) ...[
                      const SizedBox(height: 16),
                      Container(
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceVariant,
                          borderRadius: BorderRadius.circular(AppTheme.rMd),
                        ),
                        child: SwitchListTile.adaptive(
                          value: _requiresPrescription,
                          onChanged: (v) => setState(() => _requiresPrescription = v),
                          activeTrackColor: AppTheme.primary,
                          title: const Text('Requires prescription',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                          subtitle: Text(
                            _requiresPrescription
                                ? 'Orders with this item need a prescription review'
                                : 'Sold without a prescription',
                            style: const TextStyle(fontSize: 12, color: AppTheme.muted),
                          ),
                          secondary: Icon(
                            Icons.medical_services_outlined,
                            color: _requiresPrescription ? AppTheme.primary : AppTheme.muted,
                          ),
                        ),
                      ),
                    ],
                    if (attrs.isNotEmpty) ...[
                      const SizedBox(height: 24),
                      const Text(
                        'Regulatory & Compliance',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      for (int i = 0; i < attrs.length; i++) ...[
                        if (i > 0) const SizedBox(height: 12),
                        _buildAttrField(attrs[i]),
                      ],
                    ],
                    // Shown whenever the category uses stock, or the item already tracks it, so a
                    // merchant can always turn it off.
                    if (schema?.variantStock != 'off' || _trackStock) ...[
                      const SizedBox(height: 16),
                      SlideUpItem(
                        index: 7,
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceVariant,
                            borderRadius: BorderRadius.circular(AppTheme.rMd),
                          ),
                          child: Column(
                            children: [
                              SwitchListTile.adaptive(
                                value: _tracksStock,
                                onChanged: schema?.variantStock == 'required'
                                    ? null
                                    : (v) => setState(() => _trackStock = v),
                                activeTrackColor: AppTheme.primary,
                                title: const Text('Track stock',
                                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                                subtitle: Text(
                                  schema?.variantStock == 'required'
                                      ? 'Required for this category'
                                      : _tracksStock
                                          ? 'Stock is counted for this item'
                                          : 'Counts are kept and resume when tracking is turned on',
                                  style: const TextStyle(fontSize: 12, color: AppTheme.muted),
                                ),
                                secondary: Icon(
                                  Icons.inventory_2_outlined,
                                  color: _tracksStock ? AppTheme.primary : AppTheme.muted,
                                ),
                              ),
                              if (_tracksStock && !axisGroups.any((g) => g.isVariantAxis)) ...[
                                const Divider(height: 1),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                                  child: TextFormField(
                                    controller: _stockCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                      labelText: 'Stock quantity',
                                      prefixIcon: Icon(Icons.numbers_rounded),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (schema?.optionsEnabled ?? true) ...[
                      const SizedBox(height: 16),
                      SlideUpItem(
                        index: 8,
                        child: OptionGroupsEditor(
                          initialGroups: _groups,
                          schema: schema,
                          prefillTemplates: _existingItem == null,
                          variants: _variants,
                          initialPendingImages: _pendingImages,
                          onGroupsChanged: (g) => setState(() => _groups = g),
                          onPendingImagesChanged: (m) => _pendingImages = m,
                        ),
                      ),
                    ],
                    if (axisGroups.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      SlideUpItem(
                        index: 9,
                        child: VariantStockGrid(
                          axisGroups: axisGroups,
                          existingVariants: _variants,
                          basePrice: basePrice,
                          schema: schema,
                          trackStock: _tracksStock,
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
                        onPressed: (_loading || schemaLoading) ? null : _save,
                        child: _loading ? const CircularProgressIndicator(color: Colors.white) : const Text('Save Changes'),
                      ),
                    ),
                    if (_existingItem != null) ...[
                      const SizedBox(height: 12),
                      Center(
                        child: TextButton.icon(
                          onPressed: _loading ? null : _confirmDelete,
                          icon: const Icon(Icons.delete_outline_rounded, color: AppTheme.error),
                          label: const Text('Delete item',
                              style: TextStyle(color: AppTheme.error, fontWeight: FontWeight.w600)),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAttrField(SchemaAttribute attr) {
    final ctrl = _attrCtrls[attr.key]!;
    if (attr.type == 'select' && attr.choices.isNotEmpty) {
      return DropdownButtonFormField<String>(
        key: ValueKey('attr-${attr.key}'),
        initialValue: ctrl.text.isNotEmpty && attr.choices.contains(ctrl.text) ? ctrl.text : null,
        decoration: InputDecoration(labelText: attr.label),
        items: attr.choices
            .map((c) => DropdownMenuItem(value: c, child: Text(c)))
            .toList(),
        onChanged: (v) => ctrl.text = v ?? '',
        validator: attr.required ? (v) => (v == null || v.isEmpty) ? '${attr.label} is required' : null : null,
      );
    }
    return TextFormField(
      controller: ctrl,
      keyboardType: attr.type == 'number' ? TextInputType.number : TextInputType.text,
      decoration: InputDecoration(labelText: attr.label),
      validator: attr.required
          ? (v) => (v == null || v.trim().isEmpty) ? '${attr.label} is required' : null
          : null,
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
      key: ValueKey('item-category-$selectedId'),
      initialValue: selectedId,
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
