import 'dart:math';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:core/models/cart_selection.dart';
import 'package:core/models/menu_item.dart';
import 'package:core/models/menu_item_option.dart';
import 'package:core/theme.dart';
import 'package:core/ui_primitives.dart';
import 'package:core/utils/money.dart';
import 'package:core/utils/option_availability.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

class ItemDetailsSheet extends StatefulWidget {
  final MenuItem item;
  final String merchantName;
  final CartSelection? initialSelection;
  final ValueChanged<CartSelection>? onAdd;

  const ItemDetailsSheet({
    super.key,
    required this.item,
    required this.merchantName,
    this.initialSelection,
    this.onAdd,
  });

  static Future<CartSelection?> show(
    BuildContext context, {
    required MenuItem item,
    required String merchantName,
    CartSelection? initialSelection,
  }) {
    return showModalBottomSheet<CartSelection>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ItemDetailsSheet(
        item: item,
        merchantName: merchantName,
        initialSelection: initialSelection,
      ),
    );
  }

  @override
  State<ItemDetailsSheet> createState() => _ItemDetailsSheetState();
}

class _ItemDetailsSheetState extends State<ItemDetailsSheet> {
  final Set<int> _selectedOptionIds = {};
  int _quantity = 1;
  final TextEditingController _noteCtrl = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _groupKeys = {};

  String? _currentImageUrl;
  String? _inlineHint;
  int? _highlightedGroupId;

  @override
  void initState() {
    super.initState();
    _currentImageUrl = widget.item.imageUrl;

    for (final group in widget.item.optionGroups) {
      _groupKeys[group.id] = GlobalKey();
    }

    if (widget.initialSelection != null) {
      _selectedOptionIds.addAll(widget.initialSelection!.optionIds);
      _quantity = widget.initialSelection!.quantity;
      _noteCtrl.text = widget.initialSelection!.note ?? '';

      // Set initial image if an option with image was selected
      for (final optId in _selectedOptionIds) {
        final opt = _findOption(optId);
        if (opt?.imageUrl != null && opt!.imageUrl!.isNotEmpty) {
          _currentImageUrl = opt.imageUrl;
          break;
        }
      }
    } else {
      // Auto-preselect default values or required single-option groups
      for (final group in widget.item.optionGroups) {
        for (final opt in group.options) {
          if (opt.isDefault && opt.isAvailable) {
            _selectedOptionIds.add(opt.id);
            if (opt.imageUrl != null && opt.imageUrl!.isNotEmpty) {
              _currentImageUrl = opt.imageUrl;
            }
          }
        }
        if (group.isRequired && group.maxSelect == 1) {
          final selectable = group.options
              .where((o) => OptionAvailability.isSelectable(widget.item, _selectedOptionIds, o.id))
              .toList();
          if (selectable.length == 1) {
            _selectedOptionIds.add(selectable.first.id);
          }
        }
      }
    }
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  MenuItemOption? _findOption(int id) {
    for (final g in widget.item.optionGroups) {
      for (final o in g.options) {
        if (o.id == id) return o;
      }
    }
    return null;
  }

  MenuItemOptionGroup? _findGroupForOption(int id) {
    for (final g in widget.item.optionGroups) {
      for (final o in g.options) {
        if (o.id == id) return g;
      }
    }
    return null;
  }

  Color _parseHex(String hex) {
    var c = hex.replaceAll('#', '').trim();
    if (c.length == 6) c = 'FF$c';
    final val = int.tryParse(c, radix: 16) ?? 0xFF888888;
    return Color(val);
  }

  bool _isLightColor(Color c) {
    return c.computeLuminance() > 0.8;
  }

  void _onOptionTapped(MenuItemOptionGroup group, MenuItemOption option) {
    HapticFeedback.selectionClick();
    final isCurrentlySelected = _selectedOptionIds.contains(option.id);

    // If currently not selectable and cannot be selected in any variant, reject tap
    if (!isCurrentlySelected) {
      if (group.isVariantAxis) {
        final hasAnySellable = widget.item.variants.any(
          (v) => v.isSellable && v.optionIds.contains(option.id),
        );
        if (!hasAnySellable) return;
      } else {
        if (!option.isAvailable) return;
      }
    }

    setState(() {
      _inlineHint = null;

      if (group.maxSelect == 1) {
        if (isCurrentlySelected) {
          // Can only unselect if group is not required
          if (!group.isRequired) {
            _selectedOptionIds.remove(option.id);
          }
        } else {
          // Deselect existing in this group
          for (final o in group.options) {
            _selectedOptionIds.remove(o.id);
          }
          _selectedOptionIds.add(option.id);

          if (option.imageUrl != null && option.imageUrl!.isNotEmpty) {
            _currentImageUrl = option.imageUrl;
          }

          // Conflict resolution for axis groups:
          if (group.isVariantAxis) {
            // Check if any other selected axis option is now unselectable
            final toRemove = <int>[];
            for (final otherId in _selectedOptionIds) {
              final otherGroup = _findGroupForOption(otherId);
              if (otherGroup != null && otherGroup.isVariantAxis && otherGroup.id != group.id) {
                // If variant with (option.id + otherId) doesn't exist or is unavailable
                if (!OptionAvailability.isSelectable(widget.item, {option.id}, otherId)) {
                  toRemove.add(otherId);
                  final otherOpt = _findOption(otherId);
                  if (otherOpt != null) {
                    _inlineHint = "${otherOpt.name} isn't available with ${option.name}";
                  }
                }
              }
            }
            _selectedOptionIds.removeAll(toRemove);
          }
        }
      } else {
        // Multi-select group
        if (isCurrentlySelected) {
          _selectedOptionIds.remove(option.id);
        } else {
          final currentInGroup =
              group.options.where((o) => _selectedOptionIds.contains(o.id)).length;
          if (currentInGroup < group.maxSelect) {
            _selectedOptionIds.add(option.id);
            if (option.imageUrl != null && option.imageUrl!.isNotEmpty) {
              _currentImageUrl = option.imageUrl;
            }
          }
        }
      }
    });
  }

  MenuItemOptionGroup? get _firstMissingRequiredGroup {
    for (final group in widget.item.optionGroups) {
      if (group.isRequired) {
        final count = group.options.where((o) => _selectedOptionIds.contains(o.id)).length;
        if (count < group.minSelect) {
          return group;
        }
      }
    }
    return null;
  }

  double get _resolvedUnitPrice {
    final variant = OptionAvailability.variantFor(widget.item, _selectedOptionIds);
    double base = widget.item.price;

    if (variant != null) {
      base = variant.priceOverride ?? (variant.price ?? widget.item.price);
    }

    // Add-on deltas always apply. Axis deltas only count while no variant is resolved yet:
    // once one is, its price already includes them (or replaces them with an override).
    for (final optId in _selectedOptionIds) {
      final group = _findGroupForOption(optId);
      if (group != null && (!group.isVariantAxis || variant == null)) {
        final opt = _findOption(optId);
        if (opt != null) {
          base += opt.priceDelta;
        }
      }
    }

    return base;
  }

  /// Units left for the current selection, when the server reported a count (it only does so
  /// once stock is low). Null means "plenty / untracked".
  int? get _knownStockLeft {
    final variant = OptionAvailability.variantFor(widget.item, _selectedOptionIds);
    if (variant != null) {
      // Never fall back to the item-level figure here: it describes a different combination.
      return variant.stockLeft ?? variant.stockQuantity;
    }
    if (widget.item.variants.isEmpty) return widget.item.stockLeft;
    return null;
  }

  int get _maxStock => _knownStockLeft ?? 50;

  bool get _isSoldOut {
    final variant = OptionAvailability.variantFor(widget.item, _selectedOptionIds);
    if (variant != null && !variant.isSellable) return true;
    if (widget.item.trackStock && _maxStock <= 0) return true;
    return false;
  }

  void _scrollToGroup(MenuItemOptionGroup group) {
    final key = _groupKeys[group.id];
    if (key?.currentContext != null) {
      Scrollable.ensureVisible(
        key!.currentContext!,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
      setState(() {
        _highlightedGroupId = group.id;
      });
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted && _highlightedGroupId == group.id) {
          setState(() => _highlightedGroupId = null);
        }
      });
    }
  }

  void _handleConfirm() {
    final missing = _firstMissingRequiredGroup;
    if (missing != null) {
      _scrollToGroup(missing);
      return;
    }

    if (!widget.item.isAvailable || _isSoldOut) return;

    final sortedOptionIds = List<int>.from(_selectedOptionIds)..sort();
    final snapshot = <Map<String, dynamic>>[];

    for (final optId in sortedOptionIds) {
      final opt = _findOption(optId);
      final grp = _findGroupForOption(optId);
      if (opt != null && grp != null) {
        snapshot.add({
          'group_id': grp.id,
          'group_name': grp.name,
          'option_id': opt.id,
          'option_name': opt.name,
          'price_delta': opt.priceDelta,
        });
      }
    }

    final selection = CartSelection(
      item: widget.item,
      optionIds: sortedOptionIds,
      selectedOptions: snapshot,
      note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
      quantity: _quantity,
      unitPrice: _resolvedUnitPrice,
    );

    if (widget.onAdd != null) {
      widget.onAdd!(selection);
    }
    Navigator.pop(context, selection);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final maxAllowedQty = max(1, min(50, _maxStock));
    final unitPrice = _resolvedUnitPrice;
    final totalPrice = unitPrice * _quantity;
    final missingGroup = _firstMissingRequiredGroup;
    final canAdd = missingGroup == null && item.isAvailable && !_isSoldOut;

    // Collect all options with images for thumbnail strip
    final optionsWithImages = <MenuItemOption>[];
    for (final g in item.optionGroups) {
      for (final o in g.options) {
        if (o.imageUrl != null && o.imageUrl!.isNotEmpty) {
          optionsWithImages.add(o);
        }
      }
    }

    // Attributes map
    final attributesMap = (item.metadata != null && item.metadata!['attributes'] is Map)
        ? Map<String, dynamic>.from(item.metadata!['attributes'] as Map)
        : <String, dynamic>{};

    return DraggableScrollableSheet(
      initialChildSize: 0.9,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(AppTheme.rXl)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 8),
              const SheetHandle(),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 100),
                  children: [
                    // Image Container (4:3) with Close Button
                    Stack(
                      children: [
                        AspectRatio(
                          aspectRatio: 4 / 3,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(AppTheme.rLg),
                            child: _currentImageUrl != null && _currentImageUrl!.isNotEmpty
                                ? CachedNetworkImage(
                                    imageUrl: _currentImageUrl!,
                                    fit: BoxFit.cover,
                                    placeholder: (_, __) => Container(
                                      color: AppTheme.surfaceVariant,
                                    ),
                                    errorWidget: (_, __, ___) => Container(
                                      color: AppTheme.surfaceVariant,
                                      child: const Icon(Icons.restaurant_rounded, size: 48, color: AppTheme.muted),
                                    ),
                                  )
                                : Container(
                                    color: AppTheme.surfaceVariant,
                                    child: const Icon(Icons.restaurant_rounded, size: 48, color: AppTheme.muted),
                                  ),
                          ),
                        ),
                        Positioned(
                          top: 10,
                          right: 10,
                          child: CircleAvatar(
                            backgroundColor: Colors.black.withValues(alpha: 0.5),
                            radius: 18,
                            child: IconButton(
                              padding: EdgeInsets.zero,
                              icon: const Icon(Icons.close_rounded, color: Colors.white, size: 20),
                              onPressed: () => Navigator.pop(context),
                            ),
                          ),
                        ),
                      ],
                    ),

                    // Option Image Thumbnails Strip
                    if (optionsWithImages.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 52,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: optionsWithImages.length + (item.imageUrl != null ? 1 : 0),
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (ctx, i) {
                            final isDefaultItemThumb = item.imageUrl != null && i == 0;
                            final imgUrl = isDefaultItemThumb
                                ? item.imageUrl!
                                : optionsWithImages[i - (item.imageUrl != null ? 1 : 0)].imageUrl!;
                            final isSelected = _currentImageUrl == imgUrl;

                            return GestureDetector(
                              onTap: () {
                                setState(() => _currentImageUrl = imgUrl);
                              },
                              child: Container(
                                width: 52,
                                height: 52,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: isSelected ? AppTheme.primary : AppTheme.border,
                                    width: isSelected ? 2.5 : 1,
                                  ),
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: CachedNetworkImage(
                                    imageUrl: imgUrl,
                                    fit: BoxFit.cover,
                                    errorWidget: (_, __, ___) => const Icon(Icons.image, size: 20),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],

                    const SizedBox(height: 16),

                    // Name and Price
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            item.name,
                            style: GoogleFonts.inter(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.text,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          (item.fromPrice != null && _selectedOptionIds.isEmpty && item.hasOptions)
                              ? 'from ${formatNaira(item.fromPrice!)}'
                              : formatNaira(unitPrice),
                          style: GoogleFonts.inter(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.primary,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 8),

                    // Badges row: Rx, prep, instant, low stock
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (item.requiresPrescription)
                          _buildBadge(
                            '💊 Prescription Required',
                            Colors.purple.shade700,
                            Colors.purple.shade50,
                          ),
                        if (!item.requiresPrep)
                          _buildBadge(
                            '⚡ Instant (No prep)',
                            AppTheme.success,
                            AppTheme.successLight,
                          )
                        else if (item.prepTimeMinutes > 0)
                          _buildBadge(
                            '⏱ ${item.prepTimeMinutes} mins prep',
                            AppTheme.muted,
                            AppTheme.surfaceVariant,
                          ),
                        if (_isSoldOut)
                          _buildBadge(
                            'Sold out',
                            Colors.red.shade700,
                            Colors.red.shade50,
                          )
                        else if (_knownStockLeft != null && _knownStockLeft! > 0)
                          _buildBadge(
                            'Only ${_knownStockLeft!} left',
                            AppTheme.warningInk,
                            AppTheme.warningLight,
                          ),
                      ],
                    ),

                    // Inline Hint if any conflict occurred
                    if (_inlineHint != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppTheme.warningLight,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.info_outline_rounded, size: 14, color: AppTheme.warningInk),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                _inlineHint!,
                                style: GoogleFonts.inter(fontSize: 12, color: AppTheme.warningInk, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    // Description
                    if (item.description != null && item.description!.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        item.description!,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          color: AppTheme.muted,
                          height: 1.4,
                        ),
                      ),
                    ],

                    // Required Details / Attributes
                    if (attributesMap.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceSubtle,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppTheme.border.withValues(alpha: 0.5)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: attributesMap.entries.map((e) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(
                                children: [
                                  Text(
                                    '${e.key[0].toUpperCase()}${e.key.substring(1)}: ',
                                    style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: AppTheme.muted),
                                  ),
                                  Text(
                                    e.value.toString(),
                                    style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.text),
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ],

                    const SizedBox(height: 16),

                    // Option Groups
                    ...item.optionGroups.map((group) {
                      final isSelectedCount =
                          group.options.where((o) => _selectedOptionIds.contains(o.id)).length;
                      final isSatisfied = isSelectedCount >= group.minSelect;
                      final isHighlighted = _highlightedGroupId == group.id;

                      return Container(
                        key: _groupKeys[group.id],
                        margin: const EdgeInsets.only(bottom: 18),
                        padding: EdgeInsets.all(isHighlighted ? 12 : 0),
                        decoration: isHighlighted
                            ? BoxDecoration(
                                color: AppTheme.primarySoft.withValues(alpha: 0.3),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: AppTheme.primary, width: 1.5),
                              )
                            : null,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Group header
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  group.name,
                                  style: GoogleFonts.inter(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.text,
                                  ),
                                ),
                                if (group.isRequired)
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: isSatisfied
                                          ? AppTheme.success.withValues(alpha: 0.12)
                                          : AppTheme.error.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      isSatisfied ? '✓ Selected' : 'Required',
                                      style: GoogleFonts.inter(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: isSatisfied ? AppTheme.success : AppTheme.error,
                                      ),
                                    ),
                                  )
                                else
                                  Text(
                                    group.maxSelect > 1
                                        ? 'Optional · up to ${group.maxSelect}'
                                        : 'Optional',
                                    style: GoogleFonts.inter(
                                      fontSize: 11,
                                      color: AppTheme.muted,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),

                            // Render group values based on displayType
                            if (group.displayType == 'swatch')
                              _buildSwatchSelector(group)
                            else if (group.displayType == 'chips')
                              _buildChipsSelector(group)
                            else
                              _buildListSelector(group),
                          ],
                        ),
                      );
                    }),

                    // Note for the store
                    const SizedBox(height: 8),
                    Text(
                      'Add a note for the store',
                      style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _noteCtrl,
                      maxLength: 120,
                      decoration: InputDecoration(
                        hintText: 'e.g. Extra napkins, no spicy sauce',
                        hintStyle: GoogleFonts.inter(fontSize: 13, color: AppTheme.muted),
                        filled: true,
                        fillColor: AppTheme.surfaceVariant,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      ),
                    ),
                  ],
                ),
              ),

              // Pinned Bottom Bar (Quantity Stepper + Add Button)
              Container(
                padding: EdgeInsets.fromLTRB(
                  20,
                  12,
                  20,
                  max(12, MediaQuery.of(context).viewInsets.bottom + 16),
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      offset: const Offset(0, -4),
                      blurRadius: 12,
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    // Quantity Stepper (min 48x48 touch targets)
                    Container(
                      height: 48,
                      decoration: BoxDecoration(
                        border: Border.all(color: AppTheme.border),
                        borderRadius: BorderRadius.circular(AppTheme.rMd),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 48,
                            height: 48,
                            child: IconButton(
                              icon: const Icon(Icons.remove_rounded, size: 20),
                              onPressed: _quantity > 1
                                  ? () {
                                      HapticFeedback.selectionClick();
                                      setState(() => _quantity--);
                                    }
                                  : null,
                            ),
                          ),
                          Container(
                            constraints: const BoxConstraints(minWidth: 32),
                            alignment: Alignment.center,
                            child: Text(
                              '$_quantity',
                              style: GoogleFonts.inter(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 48,
                            height: 48,
                            child: IconButton(
                              icon: const Icon(Icons.add_rounded, size: 20),
                              onPressed: _quantity < maxAllowedQty
                                  ? () {
                                      HapticFeedback.selectionClick();
                                      setState(() => _quantity++);
                                    }
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),

                    // Primary Add Button
                    Expanded(
                      child: SizedBox(
                        height: 48,
                        child: ElevatedButton(
                          onPressed: canAdd ? _handleConfirm : (missingGroup != null ? () => _scrollToGroup(missingGroup) : null),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: canAdd ? AppTheme.primary : AppTheme.surfaceVariant,
                            foregroundColor: canAdd ? Colors.white : AppTheme.muted,
                            elevation: canAdd ? 2 : 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppTheme.rMd),
                            ),
                          ),
                          child: Text(
                            missingGroup != null
                                ? 'Choose ${missingGroup.name}'
                                : (_isSoldOut || !item.isAvailable)
                                    ? 'Currently unavailable'
                                    : '${widget.initialSelection != null ? "Update item" : "Add to cart"} · ${formatNaira(totalPrice)}',
                            style: GoogleFonts.inter(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBadge(String text, Color textColor, Color bgColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: GoogleFonts.inter(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: textColor,
        ),
      ),
    );
  }

  bool _isOptionTappable(MenuItemOptionGroup group, MenuItemOption opt) {
    if (group.isVariantAxis) {
      return widget.item.variants.any(
        (v) => v.isSellable && v.optionIds.contains(opt.id),
      );
    }
    return opt.isAvailable;
  }

  Widget _buildChipsSelector(MenuItemOptionGroup group) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: group.options.map((opt) {
        final isSelected = _selectedOptionIds.contains(opt.id);
        final isSelectable = isSelected ||
            OptionAvailability.isSelectable(widget.item, _selectedOptionIds, opt.id);
        final isTappable = _isOptionTappable(group, opt);

        return ChoiceChip(
          label: Text(
            opt.priceDelta > 0
                ? '${opt.name} (+${formatNaira(opt.priceDelta)})'
                : opt.name,
            style: TextStyle(
              fontSize: 13,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              decoration: !isSelectable ? TextDecoration.lineThrough : null,
              color: isSelected
                  ? Colors.white
                  : (!isSelectable ? AppTheme.muted.withValues(alpha: 0.6) : AppTheme.text),
            ),
          ),
          selected: isSelected,
          onSelected: isTappable ? (_) => _onOptionTapped(group, opt) : null,
          selectedColor: AppTheme.primary,
          backgroundColor: AppTheme.surfaceVariant,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.rSm),
            side: BorderSide(
              color: isSelected ? AppTheme.primary : AppTheme.border,
              width: isSelected ? 1.5 : 1,
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildSwatchSelector(MenuItemOptionGroup group) {
    return Wrap(
      spacing: 12,
      runSpacing: 10,
      children: group.options.map((opt) {
        final isSelected = _selectedOptionIds.contains(opt.id);
        final isSelectable = isSelected ||
            OptionAvailability.isSelectable(widget.item, _selectedOptionIds, opt.id);
        final isTappable = _isOptionTappable(group, opt);
        final swatchColor = opt.swatchHex != null ? _parseHex(opt.swatchHex!) : Colors.grey;
        final isLight = _isLightColor(swatchColor);

        return GestureDetector(
          onTap: isTappable ? () => _onOptionTapped(group, opt) : null,
          child: Opacity(
            opacity: isSelectable ? 1.0 : 0.4,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: swatchColor,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isSelected
                          ? AppTheme.primary
                          : (isLight ? AppTheme.border : Colors.transparent),
                      width: isSelected ? 3.0 : 1.5,
                    ),
                    boxShadow: isSelected
                        ? [
                            BoxShadow(
                              color: AppTheme.primary.withValues(alpha: 0.3),
                              blurRadius: 6,
                              spreadRadius: 2,
                            ),
                          ]
                        : null,
                  ),
                  child: !isSelectable
                      ? const Icon(Icons.close_rounded, size: 18, color: Colors.grey)
                      : (isSelected
                          ? Icon(
                              Icons.check_rounded,
                              size: 20,
                              color: isLight ? Colors.black : Colors.white,
                            )
                          : null),
                ),
                const SizedBox(height: 4),
                Text(
                  opt.name,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    decoration: !isSelectable ? TextDecoration.lineThrough : null,
                    color: isSelected ? AppTheme.primary : AppTheme.text,
                  ),
                ),
                if (!isSelectable)
                  Text(
                    'Sold out',
                    style: GoogleFonts.inter(fontSize: 9, color: AppTheme.error, fontWeight: FontWeight.w600),
                  ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildListSelector(MenuItemOptionGroup group) {
    return Column(
      children: group.options.map((opt) {
        final isSelected = _selectedOptionIds.contains(opt.id);
        final isSelectable = isSelected ||
            OptionAvailability.isSelectable(widget.item, _selectedOptionIds, opt.id);
        final isTappable = _isOptionTappable(group, opt);

        return InkWell(
          onTap: isTappable ? () => _onOptionTapped(group, opt) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                if (group.maxSelect == 1)
                  Container(
                    width: 20,
                    height: 20,
                    margin: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isSelected ? AppTheme.primary : AppTheme.border,
                        width: 2,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: isSelected
                        ? Container(
                            width: 10,
                            height: 10,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: AppTheme.primary,
                            ),
                          )
                        : null,
                  )
                else
                  Checkbox(
                    value: isSelected,
                    onChanged: isTappable ? (_) => _onOptionTapped(group, opt) : null,
                    activeColor: AppTheme.primary,
                  ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        opt.name,
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                          decoration: !isSelectable ? TextDecoration.lineThrough : null,
                          color: isSelectable ? AppTheme.text : AppTheme.muted,
                        ),
                      ),
                      if (!isSelectable)
                        Text(
                          'Sold out',
                          style: GoogleFonts.inter(fontSize: 11, color: AppTheme.error, fontWeight: FontWeight.w600),
                        ),
                    ],
                  ),
                ),
                if (opt.priceDelta > 0)
                  Text(
                    '+${formatNaira(opt.priceDelta)}',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.primary,
                    ),
                  ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}
