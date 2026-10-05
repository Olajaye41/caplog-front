import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:core/theme.dart';
import 'package:core/models/menu_item_option.dart';
import 'package:core/models/item_schema.dart';
import 'package:core/utils/money.dart';

class VariantStockGrid extends StatefulWidget {
  final List<MenuItemOptionGroup> axisGroups;
  final List<MenuItemVariant> existingVariants;
  final double basePrice;
  final ItemSchema? schema;

  /// Whether the item counts stock. When off, the per-combination stock fields are inactive
  /// (the backend ignores variant stock for items that don't track it).
  final bool trackStock;
  final void Function(List<MenuItemVariant> variants, bool hasErrors)
      onVariantsChanged;

  const VariantStockGrid({
    super.key,
    required this.axisGroups,
    required this.existingVariants,
    required this.basePrice,
    this.schema,
    this.trackStock = true,
    required this.onVariantsChanged,
  });

  @override
  State<VariantStockGrid> createState() => _VariantStockGridState();
}

class _VariantStockGridState extends State<VariantStockGrid> {
  late List<MenuItemVariant> _variants;
  final Map<String, TextEditingController> _stockCtrls = {};
  final Map<String, TextEditingController> _priceCtrls = {};
  final Map<String, TextEditingController> _skuCtrls = {};
  late String _axisSignature;

  @override
  void initState() {
    super.initState();
    _axisSignature = _signatureOf(widget);
    _recomputeVariants();
  }

  @override
  void didUpdateWidget(VariantStockGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The parent hands over a freshly built list on every rebuild, and the editor mutates option
    // lists in place, so compare the group/option ids and base price rather than the lists.
    final signature = _signatureOf(widget);
    if (signature != _axisSignature) {
      _axisSignature = signature;
      _recomputeVariants();
    }
  }

  static String _signatureOf(VariantStockGrid w) =>
      '${w.basePrice}|${w.axisGroups.map((g) => '${g.id}:${g.options.map((o) => o.id).join(',')}').join(';')}';

  @override
  void dispose() {
    for (final c in _stockCtrls.values) {
      c.dispose();
    }
    for (final c in _priceCtrls.values) {
      c.dispose();
    }
    for (final c in _skuCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _recomputeVariants() {
    // Generate cartesian product of all axis groups' options
    final axisOptionLists = widget.axisGroups.map((g) => g.options).toList();
    if (axisOptionLists.isEmpty ||
        axisOptionLists.any((opts) => opts.isEmpty)) {
      _variants = [];
      _notifyAfterBuild();
      return;
    }

    final combinations = _cartesianProduct(axisOptionLists);
    final isStockRequired = widget.schema?.variantStock == 'required';

    final existingMap = <String, MenuItemVariant>{};
    for (final v in widget.existingVariants) {
      final key = (List<int>.from(v.optionIds)..sort()).join(',');
      existingMap[key] = v;
    }

    final newVariants = <MenuItemVariant>[];

    for (final combo in combinations) {
      final comboIds = combo.map((o) => o.id).toList()..sort();
      final key = comboIds.join(',');

      final existing = existingMap[key];
      final stock = existing?.stockQuantity ?? (isStockRequired ? 0 : null);
      final priceOverride = existing?.priceOverride;
      final sku = existing?.sku;
      final isAvail = existing?.isAvailable ?? true;

      newVariants.add(MenuItemVariant(
        id: existing?.id ?? 0,
        optionIds: comboIds,
        sku: sku,
        priceOverride: priceOverride,
        price: priceOverride ?? widget.basePrice,
        stockQuantity: stock,
        isAvailable: isAvail,
        lowStock: stock != null && stock <= 3,
        stockLeft: stock,
      ));

      if (!_stockCtrls.containsKey(key)) {
        _stockCtrls[key] = TextEditingController(text: stock?.toString() ?? '');
      }
      if (!_priceCtrls.containsKey(key)) {
        _priceCtrls[key] = TextEditingController(
            text: priceOverride != null ? priceOverride.toString() : '');
      }
      if (!_skuCtrls.containsKey(key)) {
        _skuCtrls[key] = TextEditingController(text: sku ?? '');
      }
    }

    _variants = newVariants;
    _notifyAfterBuild();
  }

  List<List<MenuItemOption>> _cartesianProduct(
      List<List<MenuItemOption>> lists) {
    List<List<MenuItemOption>> result = [[]];
    for (final list in lists) {
      final temp = <List<MenuItemOption>>[];
      for (final acc in result) {
        for (final item in list) {
          temp.add([...acc, item]);
        }
      }
      result = temp;
    }
    return result;
  }

  String _comboLabel(List<int> optionIds) {
    final names = <String>[];
    for (final id in optionIds) {
      for (final g in widget.axisGroups) {
        for (final o in g.options) {
          if (o.id == id) {
            names.add(o.name);
          }
        }
      }
    }
    return names.join(' / ');
  }

  /// Recomputing happens while the parent is building (initState / didUpdateWidget), when the
  /// parent's setState in onVariantsChanged would throw, so report the result after the frame.
  void _notifyAfterBuild() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _notify();
    });
  }

  void _notify() {
    final isStockRequired = widget.schema?.variantStock == 'required';
    bool hasErrors = false;

    if (_variants.length > 100) {
      hasErrors = true;
    }

    if (isStockRequired) {
      for (final v in _variants) {
        if (v.stockQuantity == null) {
          hasErrors = true;
          break;
        }
      }
    }

    widget.onVariantsChanged(_variants, hasErrors);
  }

  void _bulkSetStock() {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Set All Stock Quantities'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Stock Quantity',
            hintText: 'e.g. 10',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              final val = int.tryParse(ctrl.text.trim());
              if (val != null && val >= 0) {
                setState(() {
                  for (var i = 0; i < _variants.length; i++) {
                    final v = _variants[i];
                    final key = (List<int>.from(v.optionIds)..sort()).join(',');
                    _variants[i] = MenuItemVariant(
                      id: v.id,
                      optionIds: v.optionIds,
                      sku: v.sku,
                      priceOverride: v.priceOverride,
                      price: v.price,
                      stockQuantity: val,
                      isAvailable: v.isAvailable,
                      lowStock: val <= 3,
                      stockLeft: val,
                    );
                    _stockCtrls[key]?.text = val.toString();
                  }
                });
                _notify();
              }
              Navigator.pop(ctx);
            },
            child: const Text('Apply to All'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.axisGroups.isEmpty) {
      return const SizedBox.shrink();
    }

    final isStockRequired = widget.schema?.variantStock == 'required';
    final count = _variants.length;
    final isOverLimit = count > 100;

    return Container(
      margin: const EdgeInsets.only(top: 16, bottom: 24),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(AppTheme.rLg),
        border:
            Border.all(color: isOverLimit ? AppTheme.error : AppTheme.border),
        boxShadow: AppTheme.shadowSm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Variant Stock & Combinations',
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: isOverLimit
                                ? AppTheme.errorLight
                                : AppTheme.primarySoft,
                            borderRadius: BorderRadius.circular(AppTheme.rSm),
                          ),
                          child: Text(
                            '$count combinations',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: isOverLimit
                                  ? AppTheme.error
                                  : AppTheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      isStockRequired
                          ? 'Stock per combination is required for this category'
                          : (widget.trackStock
                              ? 'Manage stock and price overrides for each combination'
                              : 'Price overrides per combination. Turn on Track Stock to count stock.'),
                      style: GoogleFonts.inter(
                          fontSize: 12, color: AppTheme.muted),
                    ),
                  ],
                ),
              ),
              if (count > 0 && widget.trackStock)
                TextButton.icon(
                  onPressed: _bulkSetStock,
                  icon: const Icon(Icons.tune_rounded, size: 16),
                  label: const Text('Bulk Stock'),
                ),
            ],
          ),
          if (isOverLimit) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.errorLight,
                borderRadius: BorderRadius.circular(AppTheme.rMd),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error_outline_rounded,
                      color: AppTheme.error, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Too many combinations ($count/100) — remove some sizes or colours',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.error,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columnSpacing: 16,
              headingRowHeight: 40,
              dataRowMinHeight: 52,
              dataRowMaxHeight: 52,
              columns: const [
                DataColumn(label: Text('Combination')),
                DataColumn(label: Text('Stock')),
                DataColumn(label: Text('Price Override')),
                DataColumn(label: Text('SKU')),
                DataColumn(label: Text('Status')),
              ],
              rows: _variants.asMap().entries.map((entry) {
                final idx = entry.key;
                final variant = entry.value;
                final key =
                    (List<int>.from(variant.optionIds)..sort()).join(',');
                final label = _comboLabel(variant.optionIds);
                final stockCtrl = _stockCtrls[key];
                final priceCtrl = _priceCtrls[key];
                final skuCtrl = _skuCtrls[key];

                final isMissingRequiredStock =
                    isStockRequired && variant.stockQuantity == null;

                return DataRow(
                  cells: [
                    DataCell(
                      Text(
                        label.isNotEmpty ? label : 'Combination #$idx',
                        style: GoogleFonts.inter(
                            fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                    ),
                    DataCell(
                      SizedBox(
                        width: 80,
                        child: TextFormField(
                          controller: stockCtrl,
                          enabled: widget.trackStock,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            hintText: !widget.trackStock
                                ? 'Off'
                                : (isStockRequired ? 'Req.' : 'Track'),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 8),
                            fillColor: isMissingRequiredStock
                                ? AppTheme.errorLight
                                : null,
                          ),
                          onChanged: (v) {
                            final sq = int.tryParse(v.trim());
                            setState(() {
                              _variants[idx] = MenuItemVariant(
                                id: variant.id,
                                optionIds: variant.optionIds,
                                sku: variant.sku,
                                priceOverride: variant.priceOverride,
                                price: variant.price,
                                stockQuantity: sq,
                                isAvailable: variant.isAvailable,
                                lowStock: sq != null && sq <= 3,
                                stockLeft: sq,
                              );
                            });
                            _notify();
                          },
                        ),
                      ),
                    ),
                    DataCell(
                      SizedBox(
                        width: 110,
                        child: TextFormField(
                          controller: priceCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: InputDecoration(
                            hintText: formatNaira(widget.basePrice),
                            prefixText: '₦',
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 8),
                          ),
                          onChanged: (v) {
                            final p = double.tryParse(v.trim());
                            setState(() {
                              _variants[idx] = MenuItemVariant(
                                id: variant.id,
                                optionIds: variant.optionIds,
                                sku: variant.sku,
                                priceOverride: p,
                                price: p ?? widget.basePrice,
                                stockQuantity: variant.stockQuantity,
                                isAvailable: variant.isAvailable,
                                lowStock: variant.lowStock,
                                stockLeft: variant.stockLeft,
                              );
                            });
                            _notify();
                          },
                        ),
                      ),
                    ),
                    DataCell(
                      SizedBox(
                        width: 90,
                        child: TextFormField(
                          controller: skuCtrl,
                          decoration: const InputDecoration(
                            hintText: 'SKU',
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                                horizontal: 8, vertical: 8),
                          ),
                          onChanged: (v) {
                            setState(() {
                              _variants[idx] = MenuItemVariant(
                                id: variant.id,
                                optionIds: variant.optionIds,
                                sku: v.trim().isEmpty ? null : v.trim(),
                                priceOverride: variant.priceOverride,
                                price: variant.price,
                                stockQuantity: variant.stockQuantity,
                                isAvailable: variant.isAvailable,
                                lowStock: variant.lowStock,
                                stockLeft: variant.stockLeft,
                              );
                            });
                            _notify();
                          },
                        ),
                      ),
                    ),
                    DataCell(
                      Switch.adaptive(
                        value: variant.isAvailable,
                        activeTrackColor: AppTheme.primary,
                        onChanged: (val) {
                          setState(() {
                            _variants[idx] = MenuItemVariant(
                              id: variant.id,
                              optionIds: variant.optionIds,
                              sku: variant.sku,
                              priceOverride: variant.priceOverride,
                              price: variant.price,
                              stockQuantity: variant.stockQuantity,
                              isAvailable: val,
                              lowStock: variant.lowStock,
                              stockLeft: variant.stockLeft,
                            );
                          });
                          _notify();
                        },
                      ),
                    ),
                  ],
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}
