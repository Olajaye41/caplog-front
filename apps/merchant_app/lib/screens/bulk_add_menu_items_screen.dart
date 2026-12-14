import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/api_client.dart';
import 'package:core/auth_store.dart';
import 'package:core/user_message.dart';
import '../api_config.dart';
import '../providers/item_schema_provider.dart';
import '../services/menu_item_saver.dart';
import '../services/menu_sheet.dart';
import '../widgets/option_groups_editor.dart';
import '../widgets/variant_stock_grid.dart';
import 'package:core/models/item_schema.dart';
import 'package:core/models/menu_item_option.dart';

class _DraftItemRow {
  final UniqueKey id = UniqueKey();
  final TextEditingController nameCtrl;
  final TextEditingController priceCtrl;
  final TextEditingController categoryCtrl;
  final TextEditingController descCtrl;
  final TextEditingController prepMinsCtrl;
  final TextEditingController stockCtrl;
  bool requiresPrep;
  bool isExpanded;
  String? error;
  bool isUploaded;

  /// Set when the item was created but its options failed. A retry updates this item.
  int? savedItemId;

  /// null means follow the merchant's acceptance setting.
  bool? requiresAcceptance;
  bool trackStock;
  bool requiresPrescription = false;
  bool showOptions = false;
  bool variantsHaveErrors = false;
  List<MenuItemOptionGroup> groups = [];
  List<MenuItemVariant> variants = [];
  Map<int, File> pendingImages = {};

  _DraftItemRow({
    String name = '',
    String price = '',
    String category = '',
    String description = '',
    this.requiresPrep = false,
    String prepMinutes = '15',
    this.requiresAcceptance,
    this.trackStock = false,
    String stock = '',
  })  : nameCtrl = TextEditingController(text: name),
        stockCtrl = TextEditingController(text: stock),
        priceCtrl = TextEditingController(text: price),
        categoryCtrl = TextEditingController(text: category),
        descCtrl = TextEditingController(text: description),
        prepMinsCtrl = TextEditingController(text: prepMinutes),
        isExpanded = false,
        isUploaded = false;

  void dispose() {
    nameCtrl.dispose();
    priceCtrl.dispose();
    categoryCtrl.dispose();
    descCtrl.dispose();
    prepMinsCtrl.dispose();
    stockCtrl.dispose();
  }
}

class BulkAddMenuItemsScreen extends StatefulWidget {
  final ApiClient? apiClient;
  final MenuSheetResult? initialSheetResult;

  const BulkAddMenuItemsScreen({
    super.key,
    this.apiClient,
    this.initialSheetResult,
  });

  @override
  State<BulkAddMenuItemsScreen> createState() => _BulkAddMenuItemsScreenState();
}

class _BulkAddMenuItemsScreenState extends State<BulkAddMenuItemsScreen> {
  final TextEditingController _defaultCategoryCtrl =
      TextEditingController(text: 'General');
  bool _defaultRequiresPrep = false;
  final TextEditingController _defaultPrepMinsCtrl =
      TextEditingController(text: '15');
  final List<_DraftItemRow> _rows = [];

  bool _isUploading = false;
  double _uploadProgress = 0.0;
  String _uploadStatus = '';
  bool _schemaDefaultApplied = false;
  int? _selectedMerchantCategoryId;

  @override
  void initState() {
    super.initState();
    if (widget.initialSheetResult != null &&
        widget.initialSheetResult!.rows.isNotEmpty) {
      for (final sheetRow in widget.initialSheetResult!.rows) {
        _addRow(
          name: sheetRow.name,
          price: sheetRow.price,
          category: sheetRow.category.isNotEmpty ? sheetRow.category : null,
          description: sheetRow.description,
          requiresPrep: sheetRow.prepMinutes > 0,
          prepMinutes: sheetRow.prepMinutes > 0
              ? sheetRow.prepMinutes.toString()
              : null,
          requiresAcceptance: sheetRow.requiresAcceptance,
          trackStock: sheetRow.trackStock,
          stockQuantity: sheetRow.stockQuantity,
          groups: sheetRow.groups,
          variants: sheetRow.variants,
        );
      }
    } else {
      _addRow();
      _addRow();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _applySchemaDefault());
  }

  Future<void> _applySchemaDefault() async {
    if (_schemaDefaultApplied || !mounted) return;
    final provider = context.read<ItemSchemaProvider?>();
    if (provider == null) return;
    final token = widget.apiClient == null ? context.read<AuthStore>().token : null;
    if (token != null && provider.schema == null) {
      await provider.fetchSchema(token);
    }
    final schema = provider.schema;
    if (schema != null && mounted) {
      // Stock is tracked by default wherever the category has stock at all.
      setState(() {
        for (final r in _rows) {
          r.trackStock = schema.variantStock != 'off';
        }
      });
    }
    if (schema != null && mounted && schema.requirePrepTime) {
      setState(() {
        _schemaDefaultApplied = true;
        _defaultRequiresPrep = true;
        for (final r in _rows) {
          r.requiresPrep = true;
        }
      });
    } else if (schema != null && mounted) {
      _schemaDefaultApplied = true;
    }
  }

  @override
  void dispose() {
    _defaultCategoryCtrl.dispose();
    _defaultPrepMinsCtrl.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  bool _sectionStockRequired() =>
      context.read<ItemSchemaProvider?>()?.schemaForCategory(_selectedMerchantCategoryId)?.variantStock == 'required';

  bool _stockDefault() {
    final schema = context.read<ItemSchemaProvider?>()?.schemaForCategory(_selectedMerchantCategoryId);
    return schema != null && schema.variantStock != 'off';
  }

  void _addRow({
    String name = '',
    String price = '',
    String? category,
    String description = '',
    bool? requiresPrep,
    String? prepMinutes,
    bool? requiresAcceptance,
    bool? trackStock,
    int? stockQuantity,
    List<MenuItemOptionGroup> groups = const [],
    List<MenuItemVariant> variants = const [],
  }) {
    final defaultCat = _defaultCategoryCtrl.text.trim();
    setState(() {
      final row = _DraftItemRow(
        name: name,
        price: price,
        category: category ?? (defaultCat.isNotEmpty ? defaultCat : 'General'),
        description: description,
        requiresPrep: requiresPrep ?? _defaultRequiresPrep,
        prepMinutes: prepMinutes ??
            (_defaultRequiresPrep ? _defaultPrepMinsCtrl.text : '15'),
        requiresAcceptance: requiresAcceptance,
        trackStock: trackStock ?? _stockDefault(),
        stock: stockQuantity?.toString() ?? '',
      );
      if (groups.isNotEmpty) {
        row.groups = groups;
        row.variants = variants;
        row.showOptions = true;
      }
      _rows.add(row);
    });
  }

  void _removeRow(int index) {
    if (index < 0 || index >= _rows.length) return;
    setState(() {
      final removed = _rows.removeAt(index);
      removed.dispose();
    });
  }

  void _applyDefaultCategoryToAll() {
    final cat = _defaultCategoryCtrl.text.trim();
    final prepMins = _defaultPrepMinsCtrl.text.trim();
    setState(() {
      for (final r in _rows) {
        if (cat.isNotEmpty) r.categoryCtrl.text = cat;
        r.requiresPrep = _defaultRequiresPrep;
        if (prepMins.isNotEmpty) r.prepMinsCtrl.text = prepMins;
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Applied presets to all ${_rows.length} items (${_defaultRequiresPrep ? "${prepMins}m prep" : "Ready immediately"})',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _importSheet() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['xlsx', 'csv'],
      withData: true,
    );
    if (!mounted || picked == null || picked.files.isEmpty) return;
    final file = picked.files.first;
    Uint8List? bytes = file.bytes;
    if (bytes == null && file.path != null) {
      try {
        bytes = File(file.path!).readAsBytesSync();
      } catch (e) {
        debugPrint('Failed to read file from path: $e');
      }
    }
    if (bytes == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not read the selected file. Please ensure storage permissions are enabled.'),
          backgroundColor: AppTheme.error,
        ),
      );
      return;
    }

    final result = parseMenuSheet(bytes, file.name);
    if (result.error != null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.error!), backgroundColor: AppTheme.error),
      );
      return;
    }

    setState(() {
      _rows.removeWhere((r) => r.nameCtrl.text.trim().isEmpty && r.priceCtrl.text.trim().isEmpty);
    });
    for (final sheetRow in result.rows) {
      _addRow(
        name: sheetRow.name,
        price: sheetRow.price,
        category: sheetRow.category.isNotEmpty ? sheetRow.category : null,
        description: sheetRow.description,
        requiresPrep: sheetRow.prepMinutes > 0,
        prepMinutes: sheetRow.prepMinutes > 0 ? sheetRow.prepMinutes.toString() : null,
        requiresAcceptance: sheetRow.requiresAcceptance,
        trackStock: sheetRow.trackStock,
        stockQuantity: sheetRow.stockQuantity,
        groups: sheetRow.groups,
        variants: sheetRow.variants,
      );
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Imported ${result.rows.length} items. Review below.'),
        backgroundColor: AppTheme.success,
      ),
    );
  }

  Future<void> _downloadTemplate() async {
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            buildMenuSheetTemplate(),
            name: menuSheetTemplateName,
            mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          ),
        ],
        subject: 'Caplog menu template',
      ),
    );
  }

  bool _validateRows() {
    bool allValid = true;
    final stockRequired = _sectionStockRequired();
    for (int i = 0; i < _rows.length; i++) {
      final r = _rows[i];
      final name = r.nameCtrl.text.trim();
      final price = double.tryParse(r.priceCtrl.text.trim());
      final cat = r.categoryCtrl.text.trim();

      String? err;
      if (name.isEmpty) {
        err = 'Item name is required';
      } else if (price == null || price <= 0) {
        err = 'Valid price is required';
      } else if (cat.isEmpty) {
        err = 'Category is required';
      } else if (r.requiresPrep) {
        final prepMins = int.tryParse(r.prepMinsCtrl.text.trim());
        if (prepMins == null || prepMins <= 0) {
          err = 'Prep time must be greater than 0';
        }
      }

      if (err == null &&
          (r.trackStock || stockRequired) &&
          !r.groups.any((g) => g.isVariantAxis) &&
          int.tryParse(r.stockCtrl.text.trim()) == null) {
        err = 'Enter the stock quantity';
      }
      if (err == null &&
          r.groups.any((g) => g.isVariantAxis) &&
          r.variantsHaveErrors) {
        err = 'Fix the variant stock and price errors';
      }

      if (err != null) {
        allValid = false;
      }
      setState(() => r.error = err);
    }
    return allValid;
  }

  /// Whether the shop section the batch is listed under needs a photo or extra details, which bulk
  /// add cannot collect.
  bool _sectionNeedsExtras(ItemSchema? schema) {
    if (schema == null) return false;
    return schema.requireItemImage || schema.attributes.any((a) => a.required);
  }

  Future<void> _submitBatch() async {
    FocusScope.of(context).unfocus();

    // Drop blank starter rows before checking count if other non-blank rows exist
    final hasNonBlank = _rows.any((r) => r.nameCtrl.text.trim().isNotEmpty || r.priceCtrl.text.trim().isNotEmpty);
    if (hasNonBlank) {
      setState(() {
        _rows.removeWhere((r) => r.nameCtrl.text.trim().isEmpty && r.priceCtrl.text.trim().isEmpty);
      });
    }

    if (_rows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please add at least one item')),
      );
      return;
    }

    if (!_validateRows()) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please fix the errors highlighted on invalid rows'),
          backgroundColor: AppTheme.error,
        ),
      );
      return;
    }

    setState(() {
      _isUploading = true;
      _uploadProgress = 0.0;
      _uploadStatus = 'Starting batch upload...';
    });

    final token =
        widget.apiClient != null ? null : context.read<AuthStore>().token;
    final api =
        widget.apiClient ?? ApiClient(baseUrl: apiBase, authToken: token);
    final saver = MenuItemSaver(api);
    final schema = context.read<ItemSchemaProvider?>()?.schemaForCategory(_selectedMerchantCategoryId);
    final sectionNeedsExtras = _sectionNeedsExtras(schema);

    int successCount = 0;
    final List<int> failedIndices = [];

    for (int i = 0; i < _rows.length; i++) {
      if (!mounted) return;
      final row = _rows[i];
      final name = row.nameCtrl.text.trim();
      final price = double.parse(row.priceCtrl.text.trim());
      final category = row.categoryCtrl.text.trim();
      final description = row.descCtrl.text.trim();

      setState(() {
        _uploadStatus = 'Adding item ${i + 1} of ${_rows.length}: "$name"...';
      });

      try {
        final itemPrepMins = row.requiresPrep
            ? (int.tryParse(row.prepMinsCtrl.text.trim()) ?? 15)
            : 0;
        final fields = <String, String>{
          'name': name,
          'price': price.toString(),
          'category': category,
          'is_available': sectionNeedsExtras ? '0' : '1',
          'requires_prep': row.requiresPrep ? '1' : '0',
          'prep_time_minutes': itemPrepMins.toString(),
        };
        if (description.isNotEmpty) fields['description'] = description;
        if (_selectedMerchantCategoryId != null) {
          fields['merchant_category_id'] = _selectedMerchantCategoryId.toString();
        }
        if (schema?.prescriptionFlag == true) {
          fields['metadata[requires_prescription]'] = row.requiresPrescription ? '1' : '0';
        }
        MenuItemSaver.applyAcceptance(fields, row.requiresAcceptance, null);

        await saver.save(
          existingId: row.savedItemId,
          fields: fields,
          options: MenuItemOptions(
            groups: row.groups,
            variants: row.variants,
            trackStock: row.trackStock || _sectionStockRequired(),
            stockQuantity: int.tryParse(row.stockCtrl.text.trim()),
            pendingImages: row.pendingImages,
          ),
        );
        if (!mounted) return;
        successCount++;
        row.isUploaded = true;
        row.error = null;
      } on MenuItemSaveIncomplete catch (e) {
        if (!mounted) return;
        debugPrint('Item "$name" saved but options failed: ${e.cause}');
        row.savedItemId = e.itemId;
        row.error = 'Saved, but its options were not: '
            '${userMessage(e.cause, fallback: 'unknown error')}. Retry to add them.';
        failedIndices.add(i);
      } catch (e) {
        if (!mounted) return;
        debugPrint('Failed to add item "$name": $e');
        row.error = userMessage(e, fallback: 'Unable to add item right now.');
        failedIndices.add(i);
      }
      setState(() => _uploadProgress = (i + 1) / _rows.length);
    }

    if (!mounted) return;

    setState(() {
      _isUploading = false;
    });

    if (failedIndices.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            sectionNeedsExtras
                ? 'All $successCount items saved as drafts! Add photos in Menu Manager > Needs Attention to publish.'
                : 'All items added! Tap an item to add sizes, colours or stock.',
          ),
          backgroundColor: AppTheme.success,
          duration: const Duration(seconds: 4),
        ),
      );
      Navigator.pop(context, true);
    } else {
      // Remove successfully uploaded rows so merchant only retries failed ones
      setState(() {
        _rows.removeWhere((r) => r.isUploaded);
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '$successCount added. ${failedIndices.length} items failed. Review errors and retry.',
          ),
          backgroundColor: AppTheme.warning,
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final schema = context.watch<ItemSchemaProvider?>()?.schemaForCategory(_selectedMerchantCategoryId);
    return PopScope(
      canPop: !_isUploading,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _isUploading) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Upload in progress. Please wait for it to complete.')),
          );
        }
      },
      child: Scaffold(
        backgroundColor: AppTheme.bg,
      body: Column(
        children: [
          PremiumHeader(
            title: 'Bulk Add Items',
            subtitle: 'Create multiple menu items at once',
            onBack: () => Navigator.pop(context),
          ),

          // Uploading progress banner
          if (_isUploading)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              color: AppTheme.primary.withValues(alpha: 0.12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppTheme.primary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _uploadStatus,
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.primary,
                          ),
                        ),
                      ),
                      Text(
                        '${(_uploadProgress * 100).toInt()}%',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: _uploadProgress,
                    backgroundColor: AppTheme.primary.withValues(alpha: 0.2),
                    color: AppTheme.primary,
                    minHeight: 4,
                  ),
                ],
              ),
            ),

          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 800),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
                  children: [
                    // Batch Configuration Card
                    SurfaceCard(
                      padding: const EdgeInsets.all(16),
                      margin: const EdgeInsets.only(bottom: 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.auto_awesome_rounded,
                                  size: 18, color: AppTheme.primary),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Batch Category & Prep Preset',
                                  style: GoogleFonts.inter(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                      const SizedBox(height: 6),
                      Text(
                        'Sets category and prep time defaults for new rows or applies to all items in current list.',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: AppTheme.muted,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _defaultCategoryCtrl,
                              decoration: InputDecoration(
                                hintText: 'Default Category (e.g. Meals, Drinks)',
                                isDense: true,
                                border: OutlineInputBorder(
                                  borderRadius:
                                      BorderRadius.circular(AppTheme.rSm),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          OutlinedButton(
                            onPressed: _applyDefaultCategoryToAll,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppTheme.primary,
                              side: const BorderSide(color: AppTheme.primary),
                              shape: RoundedRectangleBorder(
                                borderRadius:
                                    BorderRadius.circular(AppTheme.rSm),
                              ),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 10),
                            ),
                            child: const Text('Apply All',
                                style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                      Builder(builder: (context) {
                        final cats = context
                                .watch<ItemSchemaProvider?>()
                                ?.categories ??
                            [];
                        if (cats.length <= 1) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: DropdownButtonFormField<int?>(
                            key: ValueKey('section-$_selectedMerchantCategoryId'),
                            initialValue: _selectedMerchantCategoryId,
                            isDense: true,
                            decoration: InputDecoration(
                              labelText: 'Shop Section (all items)',
                              labelStyle:
                                  GoogleFonts.inter(fontSize: 12),
                              isDense: true,
                              border: OutlineInputBorder(
                                borderRadius:
                                    BorderRadius.circular(AppTheme.rSm),
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 10),
                            ),
                            items: [
                              const DropdownMenuItem<int?>(
                                value: null,
                                child: Text('Primary section (default)'),
                              ),
                              ...cats.map((c) => DropdownMenuItem<int?>(
                                    value: c.id,
                                    child: Text(c.isPrimary
                                        ? '${c.name} (primary)'
                                        : c.name),
                                  )),
                            ],
                            onChanged: (v) => setState(
                                () => _selectedMerchantCategoryId = v),
                          ),
                        );
                      }),
                      const SizedBox(height: 12),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _defaultRequiresPrep
                                    ? Icons.timer_outlined
                                    : Icons.bolt_rounded,
                                size: 16,
                                color: _defaultRequiresPrep
                                    ? AppTheme.primary
                                    : AppTheme.success,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                _defaultRequiresPrep
                                    ? 'Kitchen Prep Time'
                                    : 'Ready Immediately (0m)',
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: _defaultRequiresPrep
                                      ? AppTheme.primary
                                      : AppTheme.success,
                                ),
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Requires Prep:',
                                style: GoogleFonts.inter(
                                    fontSize: 11.5, color: AppTheme.muted),
                              ),
                              const SizedBox(width: 6),
                              Switch.adaptive(
                                value: _defaultRequiresPrep,
                                activeTrackColor: AppTheme.primary,
                                onChanged: (v) =>
                                    setState(() => _defaultRequiresPrep = v),
                              ),
                            ],
                          ),
                        ],
                      ),
                      if (_defaultRequiresPrep) ...[
                        const SizedBox(height: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Default minutes:',
                              style: GoogleFonts.inter(
                                  fontSize: 12, color: AppTheme.muted),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                SizedBox(
                                  width: 80,
                                  child: TextField(
                                    controller: _defaultPrepMinsCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: InputDecoration(
                                      isDense: true,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(
                                            AppTheme.rSm),
                                      ),
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 6),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Wrap(
                                    spacing: 6,
                                    children: [10, 15, 20, 30].map((m) {
                                      return InkWell(
                                        onTap: () => setState(() =>
                                            _defaultPrepMinsCtrl.text =
                                                m.toString()),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: _defaultPrepMinsCtrl.text ==
                                                    m.toString()
                                                ? AppTheme.primarySoft
                                                : AppTheme.surfaceVariant,
                                            borderRadius:
                                                BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            '${m}m',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight:
                                                  _defaultPrepMinsCtrl.text ==
                                                          m.toString()
                                                      ? FontWeight.w700
                                                      : FontWeight.w400,
                                              color:
                                                  _defaultPrepMinsCtrl.text ==
                                                          m.toString()
                                                      ? AppTheme.primary
                                                      : AppTheme.text,
                                            ),
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                        ],
                      ),
                    ),

                // Sheet template and import actions
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'ITEMS TO ADD (${_rows.length})',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                          color: AppTheme.muted,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _isUploading ? null : _downloadTemplate,
                      icon: const Icon(Icons.download_rounded, size: 16),
                      label: const Text('Template', style: TextStyle(fontSize: 12.5)),
                      style: TextButton.styleFrom(
                        foregroundColor: AppTheme.primary,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _isUploading ? null : _importSheet,
                      icon: const Icon(Icons.upload_file_rounded, size: 16),
                      label: const Text('Import sheet', style: TextStyle(fontSize: 12.5)),
                      style: TextButton.styleFrom(
                        foregroundColor: AppTheme.primary,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      ),
                    ),
                  ],
                ),
                if (_sectionNeedsExtras(schema)) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(AppTheme.rMd),
                      border: Border.all(color: AppTheme.primary.withValues(alpha: 0.25)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.info_outline_rounded, size: 18, color: AppTheme.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'This shop section requires photos. Items will be saved as drafts so you can attach photos in Menu Manager before publishing.',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              color: AppTheme.text,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 8),

                // Item Rows
                ..._rows.asMap().entries.map((entry) {
                  final index = entry.key;
                  final row = entry.value;
                  return _buildItemCard(index, row, schema);
                }),

                const SizedBox(height: 12),

                // Add Another Row Button
                OutlinedButton.icon(
                  onPressed: _isUploading ? null : () => _addRow(),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add Another Item Row',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.primary,
                    side: const BorderSide(color: AppTheme.primary, width: 1.5),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.rMd),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),

          // Bottom sticky action bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              boxShadow: AppTheme.shadowMd,
              border: Border(
                top: BorderSide(
                  color: AppTheme.border.withValues(alpha: 0.5),
                  width: 1,
                ),
              ),
            ),
            child: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 800),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${_rows.length} ${_rows.length == 1 ? 'Item' : 'Items'}',
                              style: GoogleFonts.inter(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                            Text(
                              'Ready to upload',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                color: AppTheme.muted,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      ElevatedButton.icon(
                        onPressed: _isUploading ? null : _submitBatch,
                        icon: const Icon(Icons.cloud_upload_rounded, size: 18),
                        label: Text('Upload (${_rows.length})'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(AppTheme.rMd),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

  Widget _buildOptionsSection(_DraftItemRow row, ItemSchema? schema) {
    final axisGroups = row.groups.where((g) => g.isVariantAxis).toList();
    final stockAllowed = schema?.variantStock != 'off';
    final stockRequired = schema?.variantStock == 'required';
    final tracks = row.trackStock || stockRequired;
    final basePrice = double.tryParse(row.priceCtrl.text.trim()) ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile.adaptive(
          dense: true,
          contentPadding: EdgeInsets.zero,
          value: row.requiresAcceptance == true,
          onChanged: _isUploading
              ? null
              : (v) => setState(() => row.requiresAcceptance = v ? true : null),
          activeTrackColor: AppTheme.primary,
          title: Text('Require order acceptance',
              style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600)),
          subtitle: Text(
            row.requiresAcceptance == true
                ? 'Orders with this item must be accepted before preparing'
                : 'Follows your merchant acceptance setting',
            style: GoogleFonts.inter(fontSize: 11.5, color: AppTheme.muted),
          ),
        ),
        if (schema?.prescriptionFlag == true)
          SwitchListTile.adaptive(
            dense: true,
            contentPadding: EdgeInsets.zero,
            value: row.requiresPrescription,
            onChanged: _isUploading ? null : (v) => setState(() => row.requiresPrescription = v),
            activeTrackColor: AppTheme.primary,
            title: Text('Requires prescription',
                style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600)),
            subtitle: Text(
              row.requiresPrescription
                  ? 'Orders with this item need a prescription review'
                  : 'Sold without a prescription',
              style: GoogleFonts.inter(fontSize: 11.5, color: AppTheme.muted),
            ),
          ),
        if (stockAllowed || row.trackStock)
          SwitchListTile.adaptive(
            dense: true,
            contentPadding: EdgeInsets.zero,
            value: tracks,
            onChanged: _isUploading || stockRequired ? null : (v) => setState(() => row.trackStock = v),
            activeTrackColor: AppTheme.primary,
            title: Text('Track stock',
                style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600)),
            subtitle: Text(
              stockRequired
                  ? 'Required for this category'
                  : tracks
                      ? 'Stock is counted for each variant'
                      : 'Counts are kept and resume when tracking is turned on',
              style: GoogleFonts.inter(fontSize: 11.5, color: AppTheme.muted),
            ),
          ),
        if (tracks && !row.groups.any((g) => g.isVariantAxis))
          TextField(
            controller: row.stockCtrl,
            keyboardType: TextInputType.number,
            style: GoogleFonts.inter(fontSize: 13.5),
            decoration: InputDecoration(
              labelText: 'Stock quantity *',
              labelStyle: GoogleFonts.inter(fontSize: 12),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppTheme.rSm)),
            ),
          ),
        if (schema?.optionsEnabled ?? true) ...[
          const SizedBox(height: 8),
          OptionGroupsEditor(
            initialGroups: row.groups,
            schema: schema,
            prefillTemplates: false,
            initialPendingImages: row.pendingImages,
            variants: row.variants,
            onGroupsChanged: (g) => setState(() {
              row.groups = g;
              if (!g.any((grp) => grp.isVariantAxis)) {
                row.variantsHaveErrors = false;
              }
            }),
            onPendingImagesChanged: (m) => row.pendingImages = m,
          ),
        ],
        if (axisGroups.isNotEmpty) ...[
          const SizedBox(height: 8),
          VariantStockGrid(
            axisGroups: axisGroups,
            existingVariants: row.variants,
            basePrice: basePrice,
            schema: schema,
            trackStock: tracks,
            onVariantsChanged: (v, hasErrors) => setState(() {
              row.variants = v;
              row.variantsHaveErrors = hasErrors;
            }),
          ),
        ],
      ],
    );
  }

  Widget _buildItemCard(int index, _DraftItemRow row, ItemSchema? schema) {
    final hasError = row.error != null;

    return SurfaceCard(
      key: row.id,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Row Header: Number, remove button, expand description
          Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: AppTheme.primary.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  '${index + 1}',
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    color: AppTheme.primary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  row.nameCtrl.text.trim().isNotEmpty
                      ? row.nameCtrl.text.trim()
                      : 'New Item #${index + 1}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
              ),
              IconButton(
                icon: Icon(
                  row.isExpanded
                      ? Icons.notes_rounded
                      : Icons.notes_outlined,
                  size: 20,
                  color: row.descCtrl.text.isNotEmpty
                      ? AppTheme.primary
                      : AppTheme.muted,
                ),
                tooltip: 'Toggle Description',
                constraints:
                    const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
                onPressed: () {
                  setState(() => row.isExpanded = !row.isExpanded);
                },
              ),
              const SizedBox(width: 4),
              // Prep time badge & toggle
              InkWell(
                onTap: () {
                  setState(() {
                    row.requiresPrep = !row.requiresPrep;
                    if (row.requiresPrep &&
                        row.prepMinsCtrl.text.trim().isEmpty) {
                      row.prepMinsCtrl.text = '15';
                    }
                  });
                },
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: row.requiresPrep
                        ? AppTheme.primary.withValues(alpha: 0.1)
                        : AppTheme.success.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: row.requiresPrep
                          ? AppTheme.primary.withValues(alpha: 0.3)
                          : AppTheme.success.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        row.requiresPrep
                            ? Icons.timer_outlined
                            : Icons.bolt_rounded,
                        size: 13,
                        color: row.requiresPrep
                            ? AppTheme.primary
                            : AppTheme.success,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        row.requiresPrep
                            ? '${row.prepMinsCtrl.text.isNotEmpty ? row.prepMinsCtrl.text : "15"}m'
                            : 'Ready (0m)',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: row.requiresPrep
                              ? AppTheme.primary
                              : AppTheme.success,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                icon: const Icon(Icons.delete_outline_rounded,
                    size: 20, color: AppTheme.error),
                tooltip: 'Delete Item',
                constraints:
                    const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
                onPressed: () => _removeRow(index),
              ),
            ],
          ),

          if (hasError) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppTheme.error.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(AppTheme.rSm),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error_outline_rounded,
                      size: 14, color: AppTheme.error),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      row.error!,
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        color: AppTheme.error,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 12),

          // Primary inputs: Name, Price, Category
          LayoutBuilder(
            builder: (context, constraints) {
              final isCompact = constraints.maxWidth < 450;
              final nameField = TextField(
                controller: row.nameCtrl,
                style: GoogleFonts.inter(fontSize: 13.5),
                decoration: InputDecoration(
                  labelText: 'Item Name *',
                  labelStyle: GoogleFonts.inter(fontSize: 12),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppTheme.rSm),
                  ),
                ),
                onChanged: (_) => setState(() {}),
              );

              final priceField = TextField(
                controller: row.priceCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: GoogleFonts.inter(fontSize: 13.5),
                decoration: InputDecoration(
                  labelText: 'Price (₦) *',
                  labelStyle: GoogleFonts.inter(fontSize: 12),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppTheme.rSm),
                  ),
                ),
              );

              final categoryField = TextField(
                controller: row.categoryCtrl,
                style: GoogleFonts.inter(fontSize: 13.5),
                decoration: InputDecoration(
                  labelText: 'Category *',
                  labelStyle: GoogleFonts.inter(fontSize: 12),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppTheme.rSm),
                  ),
                ),
              );

              if (isCompact) {
                return Column(
                  children: [
                    nameField,
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: priceField),
                        const SizedBox(width: 8),
                        Expanded(child: categoryField),
                      ],
                    ),
                  ],
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 5, child: nameField),
                  const SizedBox(width: 8),
                  Expanded(flex: 3, child: priceField),
                  const SizedBox(width: 8),
                  Expanded(flex: 4, child: categoryField),
                ],
              );
            },
          ),

          // Optional Description
          if (row.isExpanded) ...[
            const SizedBox(height: 10),
            TextField(
              controller: row.descCtrl,
              maxLines: 2,
              style: GoogleFonts.inter(fontSize: 13),
              decoration: InputDecoration(
                labelText: 'Description (Optional)',
                labelStyle: GoogleFonts.inter(fontSize: 12),
                hintText: 'Add ingredients, portion size, details...',
                hintStyle:
                    GoogleFonts.inter(fontSize: 12, color: AppTheme.muted),
                isDense: true,
                contentPadding: const EdgeInsets.all(10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppTheme.rSm),
                ),
              ),
            ),
          ],

          // Options, variants and stock
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _isUploading
                  ? null
                  : () => setState(() => row.showOptions = !row.showOptions),
              icon: Icon(
                row.showOptions ? Icons.expand_less_rounded : Icons.tune_rounded,
                size: 16,
              ),
              label: Text(
                row.showOptions ? 'Hide options & stock' : 'Options, variants & stock',
                style: const TextStyle(fontSize: 12.5),
              ),
              style: TextButton.styleFrom(
                foregroundColor: AppTheme.primary,
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              ),
            ),
          ),
          if (row.showOptions) _buildOptionsSection(row, schema),
        ],
      ),
    );
  }
}
