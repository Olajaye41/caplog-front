import 'dart:io';
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:core/theme.dart';
import 'package:core/models/menu_item_option.dart';
import 'package:core/models/item_schema.dart';
import '../utils/field_text.dart';

class OptionGroupsEditor extends StatefulWidget {
  final List<MenuItemOptionGroup> initialGroups;
  final ItemSchema? schema;
  final ValueChanged<List<MenuItemOptionGroup>> onGroupsChanged;

  /// Photos chosen for options but not uploaded yet, keyed by option id (a negative temporary
  /// id for options that don't exist on the server yet). The photo endpoint needs a saved
  /// option, so the form uploads these after the groups are saved.
  final Map<int, File> initialPendingImages;
  final ValueChanged<Map<int, File>>? onPendingImagesChanged;

  /// Overridable so tests don't need the platform image picker.
  final Future<File?> Function()? imagePicker;

  /// The item's current variant combinations, so removing an option can warn about stock on them.
  final List<MenuItemVariant> variants;

  /// Adds the category's template groups when [initialGroups] is empty. Only new items want this;
  /// editing an existing item must not add groups the merchant never chose.
  final bool prefillTemplates;

  const OptionGroupsEditor({
    super.key,
    required this.initialGroups,
    this.schema,
    required this.onGroupsChanged,
    this.initialPendingImages = const {},
    this.onPendingImagesChanged,
    this.imagePicker,
    this.prefillTemplates = true,
    this.variants = const [],
  });

  @override
  State<OptionGroupsEditor> createState() => _OptionGroupsEditorState();
}

class _OptionGroupsEditorState extends State<OptionGroupsEditor> {
  late List<MenuItemOptionGroup> _groups;
  late final Map<int, File> _pendingImages =
      Map.of(widget.initialPendingImages);

  // New groups/options are given decrementing negative IDs instead of a shared `0` sentinel.
  // With `0`, every brand-new option on a brand-new item collided on the same ID, so once the
  // variant grid sorted a combination's option IDs (`comboIds..sort()`), two entirely
  // different combinations (e.g. S/Navy and M/Black) could both key to "0,0" and overwrite
  // each other — and after saving there was no way to tell which real ID a given `0` in a
  // variant's optionIds list was supposed to become, since nothing distinguished them.
  // Negative temp IDs stay unique through local editing, so the remap after saving (see
  // menu_item_form_screen.dart's _syncOptionGroups) can unambiguously replace each one.
  int _nextTempId = -1;
  int _newTempId() => _nextTempId--;

  int get _maxGroups => widget.schema?.limits['max_groups'] ?? 10;
  int get _maxValuesPerGroup => widget.schema?.limits['max_values_per_group'] ?? 30;
  int get _maxAxes => widget.schema?.limits['max_axes'] ?? 3;

  /// Text controllers for option fields, keyed by option id, so a field's text can be selected.
  final Map<String, TextEditingController> _textCtrls = {};

  TextEditingController _textCtrl(String key, String text) =>
      _textCtrls.putIfAbsent(key, () => TextEditingController(text: text));

  static const List<String> _palette = [
    '#111111',
    '#FFFFFF',
    '#1F2A44',
    '#E63946',
    '#2A9D8F',
    '#E76F51',
    '#457B9D',
    '#F4A261',
    '#6A4C93',
    '#8D99AE',
    '#2B2D42',
    '#D90429',
  ];

  @override
  void initState() {
    super.initState();
    _groups = widget.initialGroups
        .map((g) => MenuItemOptionGroup(
              id: g.id,
              templateKey: g.templateKey,
              name: g.name,
              displayType: g.displayType,
              minSelect: g.minSelect,
              maxSelect: g.maxSelect,
              isVariantAxis: g.isVariantAxis,
              sortOrder: g.sortOrder,
              options: g.options
                  .map((o) => MenuItemOption(
                        id: o.id,
                        name: o.name,
                        priceDelta: o.priceDelta,
                        swatchHex: o.swatchHex,
                        imageUrl: o.imageUrl,
                        isAvailable: o.isAvailable,
                        isDefault: o.isDefault,
                        sortOrder: o.sortOrder,
                      ))
                  .toList(),
            ))
        .toList();

    // Temporary ids must not collide with ids already in use (e.g. groups imported from a sheet).
    final usedIds = [for (final g in _groups) ...[g.id, for (final o in g.options) o.id]];
    _nextTempId = usedIds.fold<int>(0, (lowest, id) => id < lowest ? id : lowest) - 1;

    // If new item and groups are empty, pre-fill from schema templates
    if (_groups.isEmpty && widget.schema != null && widget.prefillTemplates) {
      for (final t in widget.schema!.optionTemplates) {
        final isAxis = t.isVariantAxis && widget.schema!.variantStock != 'off';
        _groups.add(MenuItemOptionGroup(
          id: _newTempId(),
          templateKey: t.key,
          name: t.name,
          displayType: t.displayType,
          // The server requires a variant axis to pick exactly one option.
          minSelect: isAxis ? 1 : t.minSelect,
          maxSelect: isAxis ? 1 : t.maxSelect,
          isVariantAxis: isAxis,
          sortOrder: _groups.length,
          options: t.values
              .map((v) => MenuItemOption(
                    id: _newTempId(),
                    name: v.name,
                    priceDelta: v.defaultPriceDelta,
                    swatchHex: v.swatchHex,
                    isAvailable: true,
                  ))
              .toList(),
        ));
      }
      // The parent only learns about template groups through _notify, so report them once built.
      if (_groups.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _notify();
        });
      }
    }
  }

  @override
  void dispose() {
    for (final c in _textCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _notify() {
    widget.onGroupsChanged(_groups);
  }

  Future<File?> _defaultPickImage() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 85,
    );
    return picked == null ? null : File(picked.path);
  }

  Future<void> _pickOptionImage(int optionId) async {
    try {
      final file = await (widget.imagePicker ?? _defaultPickImage)();
      if (file == null || !mounted) return;
      if (file.lengthSync() > 5 * 1024 * 1024) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Image file is too large (must be under 5 MB).')),
        );
        return;
      }
      setState(() => _pendingImages[optionId] = file);
      widget.onPendingImagesChanged?.call(Map.of(_pendingImages));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error picking image: $e')),
      );
    }
  }

  Widget _optionThumb(MenuItemOption opt) {
    final pending = _pendingImages[opt.id];
    final Widget content;
    if (pending != null) {
      content = Image.file(pending, width: 32, height: 32, fit: BoxFit.cover);
    } else if (opt.imageUrl != null && opt.imageUrl!.isNotEmpty) {
      content = CachedNetworkImage(
        imageUrl: opt.imageUrl!,
        width: 32,
        height: 32,
        fit: BoxFit.cover,
        errorWidget: (_, __, ___) =>
            const Icon(Icons.image_not_supported_outlined, size: 16),
      );
    } else {
      content = const Icon(Icons.add_photo_alternate_outlined,
          size: 18, color: AppTheme.muted);
    }

    return Tooltip(
      message: 'Option photo',
      child: InkWell(
        key: ValueKey('option-photo-${opt.id}'),
        onTap: () => _pickOptionImage(opt.id),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 32,
          height: 32,
          margin: const EdgeInsets.only(right: 8),
          clipBehavior: Clip.antiAlias,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppTheme.surfaceVariant,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppTheme.border),
          ),
          child: content,
        ),
      ),
    );
  }

  bool _isTemplateLocked(MenuItemOptionGroup group) {
    if (widget.schema == null || group.templateKey == null) return false;
    for (final t in widget.schema!.optionTemplates) {
      if (t.key == group.templateKey) {
        return t.locked;
      }
    }
    return false;
  }

  bool _allowCustomValues(MenuItemOptionGroup group) {
    if (widget.schema == null || group.templateKey == null) return true;
    for (final t in widget.schema!.optionTemplates) {
      if (t.key == group.templateKey) {
        return t.allowCustomValues;
      }
    }
    return true;
  }

  int get _axisCount => _groups.where((g) => g.isVariantAxis).length;

  void _addGroup() {
    if (_groups.length >= _maxGroups) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Maximum $_maxGroups option groups allowed')),
      );
      return;
    }

    setState(() {
      _groups.add(MenuItemOptionGroup(
        id: _newTempId(),
        name: 'New Option Group',
        displayType: 'chips',
        minSelect: 0,
        maxSelect: 1,
        isVariantAxis: false,
        sortOrder: _groups.length,
        options: [],
      ));
    });
    _notify();
  }

  /// Removing an option or axis drops the combinations that use it. If any of them carry stock,
  /// the merchant confirms first, because that stock leaves with them.
  Future<bool> _confirmStockLoss(Set<int> optionIds) async {
    final stocked = widget.variants
        .where((v) => v.stockQuantity != null && v.optionIds.any(optionIds.contains))
        .length;
    if (stocked == 0) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove stock too?'),
        content: Text('$stocked combination${stocked == 1 ? '' : 's'} with stock will be removed, '
            'and their counts with them.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove', style: TextStyle(color: AppTheme.error)),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _removeGroup(int index) async {
    final ids = _groups[index].options.map((o) => o.id).toSet();
    if (!await _confirmStockLoss(ids) || !mounted) return;
    setState(() {
      _groups.removeAt(index);
    });
    _notify();
  }

  void _addOption(int groupIndex) {
    final group = _groups[groupIndex];
    if (group.options.length >= _maxValuesPerGroup) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Maximum $_maxValuesPerGroup options per group allowed')),
      );
      return;
    }

    setState(() {
      group.options.add(MenuItemOption(
        id: _newTempId(),
        name: 'New Option',
        priceDelta: 0.0,
        isAvailable: true,
        sortOrder: group.options.length,
      ));
    });
    _notify();
  }

  /// Copies a group with some fields replaced. Used by the controls that edit one field at a time.
  MenuItemOptionGroup _copyGroup(MenuItemOptionGroup g, {int? minSelect, int? maxSelect}) {
    return MenuItemOptionGroup(
      id: g.id,
      templateKey: g.templateKey,
      name: g.name,
      displayType: g.displayType,
      minSelect: minSelect ?? g.minSelect,
      maxSelect: maxSelect ?? g.maxSelect,
      isVariantAxis: g.isVariantAxis,
      sortOrder: g.sortOrder,
      options: g.options,
    );
  }

  MenuItemOption _copyOption(MenuItemOption o, {bool? isDefault}) {
    return MenuItemOption(
      id: o.id,
      name: o.name,
      priceDelta: o.priceDelta,
      swatchHex: o.swatchHex,
      imageUrl: o.imageUrl,
      isAvailable: o.isAvailable,
      isDefault: isDefault ?? o.isDefault,
      sortOrder: o.sortOrder,
    );
  }

  /// Marks an option as the default. A single-choice group has only one default, so the others
  /// are cleared.
  void _toggleDefault(int groupIndex, int optIndex) {
    final group = _groups[groupIndex];
    final becomesDefault = !group.options[optIndex].isDefault;
    setState(() {
      for (var i = 0; i < group.options.length; i++) {
        if (i == optIndex) {
          group.options[i] = _copyOption(group.options[i], isDefault: becomesDefault);
        } else if (becomesDefault && group.maxSelect <= 1) {
          group.options[i] = _copyOption(group.options[i], isDefault: false);
        }
      }
    });
    _notify();
  }

  Future<void> _removeOption(int groupIndex, int optIndex) async {
    final removed = _groups[groupIndex].options[optIndex];
    if (!await _confirmStockLoss({removed.id}) || !mounted) return;
    setState(() {
      _groups[groupIndex].options.removeAt(optIndex);
      _pendingImages.remove(removed.id);
    });
    _notify();
    widget.onPendingImagesChanged?.call(Map.of(_pendingImages));
  }

  @override
  Widget build(BuildContext context) {
    final maxGroups = widget.schema?.limits['max_groups'] ?? 10;
    final variantStockAllowed = widget.schema?.variantStock != 'off';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Item Options & Variants',
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  Text(
                    'Add sizes, colours, pack sizes, or add-on extras',
                    style:
                        GoogleFonts.inter(fontSize: 12, color: AppTheme.muted),
                  ),
                ],
              ),
            ),
            if (_groups.length < maxGroups)
              TextButton.icon(
                onPressed: _addGroup,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add Group'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (_groups.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppTheme.surfaceVariant,
              borderRadius: BorderRadius.circular(AppTheme.rMd),
              border: Border.all(color: AppTheme.border),
            ),
            child: Center(
              child: Text(
                'No option groups configured. Tap "Add Group" to add options.',
                style: GoogleFonts.inter(color: AppTheme.muted, fontSize: 13),
              ),
            ),
          )
        else
          ..._groups.asMap().entries.map((entry) {
            final idx = entry.key;
            final group = entry.value;
            final isLocked = _isTemplateLocked(group);
            final allowCustom = _allowCustomValues(group);

            return Container(
              key: ValueKey('option-group-${group.id}'),
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(AppTheme.rLg),
                border: Border.all(color: AppTheme.border),
                boxShadow: AppTheme.shadowSm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Group Header
                  Row(
                    children: [
                      Expanded(
                        child: isLocked
                            ? Text(
                                group.name,
                                style: GoogleFonts.inter(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              )
                            : TextFormField(
                                initialValue: group.name,
                                decoration: const InputDecoration(
                                  labelText: 'Group Name',
                                  isDense: true,
                                ),
                                onChanged: (v) {
                                  _groups[idx] = MenuItemOptionGroup(
                                    id: group.id,
                                    templateKey: group.templateKey,
                                    name: v.trim(),
                                    displayType: group.displayType,
                                    minSelect: group.minSelect,
                                    maxSelect: group.maxSelect,
                                    isVariantAxis: group.isVariantAxis,
                                    sortOrder: group.sortOrder,
                                    options: group.options,
                                  );
                                  _notify();
                                },
                              ),
                      ),
                      if (!isLocked)
                        IconButton(
                          icon: const Icon(Icons.delete_outline_rounded,
                              color: AppTheme.error),
                          tooltip: 'Delete Group',
                          onPressed: () => _removeGroup(idx),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Display Type & Settings Row
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final dropdown = DropdownButtonFormField<String>(
                        initialValue: group.displayType,
                        isExpanded: true,
                        decoration: const InputDecoration(
                            labelText: 'Display Type', isDense: true),
                        items: const [
                          DropdownMenuItem(
                              value: 'chips',
                              child: Text('Buttons / Chips',
                                  overflow: TextOverflow.ellipsis)),
                          DropdownMenuItem(
                              value: 'swatch',
                              child: Text('Colour Swatches',
                                  overflow: TextOverflow.ellipsis)),
                          DropdownMenuItem(
                              value: 'list',
                              child: Text('List selection',
                                  overflow: TextOverflow.ellipsis)),
                        ],
                        onChanged: (val) {
                          if (val == null) return;
                          setState(() {
                            _groups[idx] = MenuItemOptionGroup(
                              id: group.id,
                              templateKey: group.templateKey,
                              name: group.name,
                              displayType: val,
                              minSelect: group.minSelect,
                              maxSelect: group.maxSelect,
                              isVariantAxis: group.isVariantAxis,
                              sortOrder: group.sortOrder,
                              options: group.options,
                            );
                          });
                          _notify();
                        },
                      );
                      final requiredRow = Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Checkbox(
                            value: group.isRequired,
                            onChanged: group.isVariantAxis
                                ? null // Axis groups must be required
                                : (v) {
                                    setState(() {
                                      _groups[idx] = MenuItemOptionGroup(
                                        id: group.id,
                                        templateKey: group.templateKey,
                                        name: group.name,
                                        displayType: group.displayType,
                                        minSelect: (v == true) ? 1 : 0,
                                        maxSelect: group.maxSelect < 1
                                            ? 1
                                            : group.maxSelect,
                                        isVariantAxis: group.isVariantAxis,
                                        sortOrder: group.sortOrder,
                                        options: group.options,
                                      );
                                    });
                                    _notify();
                                  },
                          ),
                          const Text('Required',
                              style: TextStyle(fontSize: 13)),
                        ],
                      );
                      if (constraints.maxWidth < 300) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            dropdown,
                            requiredRow,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: dropdown),
                          const SizedBox(width: 12),
                          requiredRow,
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 12),

                  // How many choices the customer may make. Axis groups always pick one.
                  if (!group.isVariantAxis) ...[
                    DropdownButtonFormField<int>(
                      key: ValueKey('max-select-${group.id}-${group.maxSelect}'),
                      initialValue: group.maxSelect,
                      isExpanded: true,
                      decoration: const InputDecoration(
                          labelText: 'Choices allowed', isDense: true),
                      items: [
                        for (var n = 1;
                            n <= math.min(_maxValuesPerGroup, math.max(group.options.length, group.maxSelect));
                            n++)
                          DropdownMenuItem(
                              value: n,
                              child: Text(n == 1 ? 'Pick 1' : 'Pick up to $n')),
                      ],
                      onChanged: (val) {
                        if (val == null) return;
                        setState(() {
                          _groups[idx] = _copyGroup(group,
                              maxSelect: val,
                              minSelect: group.minSelect > val ? val : null);
                        });
                        _notify();
                      },
                    ),
                    const SizedBox(height: 12),
                  ],

                  // Variant axis switch
                  if (variantStockAllowed || group.isVariantAxis) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: group.isVariantAxis
                            ? AppTheme.primarySoft.withAlpha(50)
                            : AppTheme.surfaceVariant,
                        borderRadius: BorderRadius.circular(AppTheme.rMd),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Use as a variant axis (e.g. size, colour)',
                                  style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                                Text(
                                  variantStockAllowed
                                      ? 'Creates separate stock combinations (e.g. Size × Colour)'
                                      : 'Not available for this category. Turn off to save.',
                                  style: GoogleFonts.inter(
                                      fontSize: 11, color: AppTheme.muted),
                                ),
                              ],
                            ),
                          ),
                          Switch.adaptive(
                            value: group.isVariantAxis,
                            activeTrackColor: AppTheme.primary,
                            onChanged: (val) async {
                              if (val && !variantStockAllowed) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content: Text(
                                          'Variants are not available for this category.')),
                                );
                                return;
                              }
                              if (val && _axisCount >= _maxAxes) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content: Text(
                                          'Maximum $_maxAxes variant axes allowed')),
                                );
                                return;
                              }
                              // Turning an axis off removes its combinations, and any stock on them.
                              if (!val &&
                                  !await _confirmStockLoss(group.options.map((o) => o.id).toSet())) {
                                return;
                              }
                              if (!mounted) return;
                              setState(() {
                                _groups[idx] = MenuItemOptionGroup(
                                  id: group.id,
                                  templateKey: group.templateKey,
                                  name: group.name,
                                  displayType: group.displayType,
                                  // A group that stops being an axis is no longer required.
                                  minSelect: val ? 1 : 0,
                                  maxSelect: val ? 1 : group.maxSelect,
                                  isVariantAxis: val,
                                  sortOrder: group.sortOrder,
                                  options: group.options,
                                );
                              });
                              _notify();
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  // Options List
                  Text(
                    'Options (${group.options.length})',
                    style: GoogleFonts.inter(
                        fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  ...group.options.asMap().entries.map((optEntry) {
                    final optIdx = optEntry.key;
                    final opt = optEntry.value;

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Column(
                        children: [
                          // Row 1: swatch + thumb + name + remove
                          Row(
                            children: [
                              if (group.displayType == 'swatch')
                                GestureDetector(
                                  onTap: () => _pickSwatchColor(idx, optIdx),
                                  child: Container(
                                    width: 32,
                                    height: 32,
                                    margin: const EdgeInsets.only(right: 8),
                                    decoration: BoxDecoration(
                                      color: opt.swatchHex != null
                                          ? _parseHexColor(opt.swatchHex!)
                                          : Colors.grey,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                          color: AppTheme.border, width: 2),
                                    ),
                                  ),
                                ),
                              _optionThumb(opt),
                              Expanded(
                                child: TextFormField(
                                  controller: _textCtrl('name-${opt.id}', opt.name),
                                  onTap: () => selectAllText(_textCtrl('name-${opt.id}', opt.name)),
                                  decoration: const InputDecoration(
                                    hintText: 'Option name (e.g. M)',
                                    isDense: true,
                                  ),
                                  onChanged: (v) {
                                    group.options[optIdx] = MenuItemOption(
                                      id: opt.id,
                                      name: v.trim(),
                                      priceDelta: opt.priceDelta,
                                      swatchHex: opt.swatchHex,
                                      imageUrl: opt.imageUrl,
                                      isAvailable: opt.isAvailable,
                                      isDefault: opt.isDefault,
                                      sortOrder: opt.sortOrder,
                                    );
                                    _notify();
                                  },
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.close_rounded,
                                    size: 20, color: AppTheme.muted),
                                onPressed: () => _removeOption(idx, optIdx),
                              ),
                            ],
                          ),
                          // Row 2: price delta + available toggle
                          Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 120,
                                    child: TextFormField(
                                      controller: _textCtrl(
                                          'price-${opt.id}', priceFieldText(opt.priceDelta)),
                                      onTap: () => selectAllText(_textCtrl(
                                          'price-${opt.id}', priceFieldText(opt.priceDelta))),
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                              decimal: true),
                                      decoration: const InputDecoration(
                                        hintText: '0',
                                        prefixText: '+₦',
                                        isDense: true,
                                      ),
                                      onChanged: (v) {
                                        final p =
                                            double.tryParse(v.trim()) ?? 0.0;
                                        group.options[optIdx] = MenuItemOption(
                                          id: opt.id,
                                          name: opt.name,
                                          priceDelta: p < 0 ? 0.0 : p,
                                          swatchHex: opt.swatchHex,
                                          imageUrl: opt.imageUrl,
                                          isAvailable: opt.isAvailable,
                                          isDefault: opt.isDefault,
                                          sortOrder: opt.sortOrder,
                                        );
                                        _notify();
                                      },
                                    ),
                                  ),
                                  const Spacer(),
                                  IconButton(
                                    icon: Icon(
                                      opt.isDefault ? Icons.star_rounded : Icons.star_border_rounded,
                                      color: opt.isDefault ? AppTheme.primary : AppTheme.muted,
                                      size: 22,
                                    ),
                                    tooltip: opt.isDefault ? 'Default option' : 'Make default',
                                    onPressed: () => _toggleDefault(idx, optIdx),
                                  ),
                                  IconButton(
                                    icon: Icon(
                                      opt.isAvailable
                                          ? Icons.check_circle_rounded
                                          : Icons.cancel_outlined,
                                      color: opt.isAvailable
                                          ? AppTheme.success
                                          : AppTheme.muted,
                                      size: 22,
                                    ),
                                    tooltip: opt.isAvailable
                                        ? 'In stock'
                                        : 'Out of stock',
                                    onPressed: () {
                                      setState(() {
                                        group.options[optIdx] = MenuItemOption(
                                          id: opt.id,
                                          name: opt.name,
                                          priceDelta: opt.priceDelta,
                                          swatchHex: opt.swatchHex,
                                          imageUrl: opt.imageUrl,
                                          isAvailable: !opt.isAvailable,
                                          isDefault: opt.isDefault,
                                          sortOrder: opt.sortOrder,
                                        );
                                      });
                                      _notify();
                                    },
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    );
                  }),

                  if (allowCustom)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => _addOption(idx),
                        icon: const Icon(Icons.add_rounded, size: 16),
                        label: Text(
                            'Add ${group.name.isNotEmpty ? group.name : "Option"}'),
                      ),
                    ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Color _parseHexColor(String hex) {
    try {
      final clean = hex.replaceAll('#', '');
      return Color(int.parse('FF$clean', radix: 16));
    } catch (_) {
      return Colors.black;
    }
  }

  void _pickSwatchColor(int groupIdx, int optIdx) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppTheme.rLg)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Choose Swatch Colour',
                style: GoogleFonts.inter(
                    fontWeight: FontWeight.w700, fontSize: 16),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: _palette.map((hex) {
                  final c = _parseHexColor(hex);
                  return GestureDetector(
                    onTap: () {
                      final opt = _groups[groupIdx].options[optIdx];
                      setState(() {
                        _groups[groupIdx].options[optIdx] = MenuItemOption(
                          id: opt.id,
                          name: opt.name,
                          priceDelta: opt.priceDelta,
                          swatchHex: hex,
                          imageUrl: opt.imageUrl,
                          isAvailable: opt.isAvailable,
                          isDefault: opt.isDefault,
                          sortOrder: opt.sortOrder,
                        );
                      });
                      _notify();
                      Navigator.pop(ctx);
                    },
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppTheme.border, width: 2),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    );
  }
}
