import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:core/theme.dart';
import 'package:core/models/menu_item_option.dart';
import 'package:core/models/item_schema.dart';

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

  const OptionGroupsEditor({
    super.key,
    required this.initialGroups,
    this.schema,
    required this.onGroupsChanged,
    this.initialPendingImages = const {},
    this.onPendingImagesChanged,
    this.imagePicker,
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

    // If new item and groups are empty, pre-fill from schema templates
    if (_groups.isEmpty && widget.schema != null) {
      for (final t in widget.schema!.optionTemplates) {
        _groups.add(MenuItemOptionGroup(
          id: _newTempId(),
          templateKey: t.key,
          name: t.name,
          displayType: t.displayType,
          minSelect: t.minSelect,
          maxSelect: t.maxSelect,
          isVariantAxis:
              t.isVariantAxis && widget.schema!.variantStock != 'off',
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
    if (_groups.length >= (widget.schema?.limits['max_groups'] ?? 10)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Maximum 10 option groups allowed')),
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

  void _removeGroup(int index) {
    setState(() {
      _groups.removeAt(index);
    });
    _notify();
  }

  void _addOption(int groupIndex) {
    final group = _groups[groupIndex];
    if (group.options.length >=
        (widget.schema?.limits['max_values_per_group'] ?? 30)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Maximum 30 options per group allowed')),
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

  void _removeOption(int groupIndex, int optIndex) {
    final removed = _groups[groupIndex].options[optIndex];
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

                  // Variant Axis Switch (Track Stock)
                  if (variantStockAllowed) ...[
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
                                  'Track stock for this option (Variant Axis)',
                                  style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 13,
                                  ),
                                ),
                                Text(
                                  'Creates separate stock combinations (e.g. Size × Colour)',
                                  style: GoogleFonts.inter(
                                      fontSize: 11, color: AppTheme.muted),
                                ),
                              ],
                            ),
                          ),
                          Switch.adaptive(
                            value: group.isVariantAxis,
                            activeTrackColor: AppTheme.primary,
                            onChanged: (val) {
                              if (val && _axisCount >= 3) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                      content: Text(
                                          'Maximum 3 variant axes allowed')),
                                );
                                return;
                              }
                              setState(() {
                                _groups[idx] = MenuItemOptionGroup(
                                  id: group.id,
                                  templateKey: group.templateKey,
                                  name: group.name,
                                  displayType: group.displayType,
                                  minSelect: val ? 1 : group.minSelect,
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
                                  initialValue: opt.name,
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
                          if (!group.isVariantAxis)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 120,
                                    child: TextFormField(
                                      initialValue: opt.priceDelta > 0
                                          ? opt.priceDelta.toString()
                                          : '',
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
