import 'dart:convert';
import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:core/models/menu_item_option.dart';

const menuSheetTemplateName = 'caplog-menu-template.xlsx';

/// Fixed leading column names the sheet must use, in template order. Matching ignores case and
/// spaces. Option groups follow these columns in repeating blocks — see [_parseOptionGroupColumns].
const menuSheetColumns = [
  'name',
  'price',
  'category',
  'description',
  'prep_minutes',
  'requires_acceptance',
  'track_stock',
  'stock_quantity',
];

class MenuSheetRow {
  final String name;
  final String price;
  final String category;
  final String description;

  /// 0 means the item is ready immediately.
  final int prepMinutes;

  /// null means follow the merchant's acceptance setting.
  final bool? requiresAcceptance;
  final bool trackStock;

  /// Item-level stock when track_stock is yes and the item has no variants.
  final int? stockQuantity;

  /// Option groups parsed from the option-group column blocks. Empty when there are none.
  final List<MenuItemOptionGroup> groups;

  /// Variants parsed from stock typed against options on a variant-axis group. Empty when no
  /// group is marked as a variant axis, or none of its options had a stock number.
  final List<MenuItemVariant> variants;

  const MenuSheetRow({
    required this.name,
    required this.price,
    required this.category,
    required this.description,
    required this.prepMinutes,
    required this.requiresAcceptance,
    required this.trackStock,
    this.stockQuantity,
    this.groups = const [],
    this.variants = const [],
  });
}

class MenuSheetResult {
  final List<MenuSheetRow> rows;
  final String? error;

  const MenuSheetResult.ok(this.rows) : error = null;
  const MenuSheetResult.failed(this.error) : rows = const [];
}

/// Builds the Excel template merchants fill in before importing.
///
/// Option groups are columns, not a packed cell. Each group occupies a block of columns:
/// `option_group, min_max, is_variant, option, stock, option, stock, ...` — as many `option`/
/// `stock` pairs as the group has options. To add another group, repeat the same block of
/// columns right after the previous one.
Uint8List buildMenuSheetTemplate() {
  final excel = Excel.createExcel();
  final sheetName = excel.getDefaultSheet() ?? 'Sheet1';
  final sheet = excel[sheetName];
  sheet.appendRow([
    ...menuSheetColumns.map((c) => TextCellValue(c)),
    TextCellValue('option_group'),
    TextCellValue('min_max'),
    TextCellValue('is_variant'),
    TextCellValue('option'),
    TextCellValue('stock'),
    TextCellValue('option'),
    TextCellValue('stock'),
    TextCellValue('option_group'),
    TextCellValue('min_max'),
    TextCellValue('is_variant'),
    TextCellValue('option'),
    TextCellValue('stock'),
    TextCellValue('option'),
    TextCellValue('stock'),
  ]);
  sheet.appendRow([
    TextCellValue('Jollof Rice'),
    const IntCellValue(2500),
    TextCellValue('Meals'),
    TextCellValue('Party-style jollof'),
    const IntCellValue(15),
    TextCellValue('no'),
    TextCellValue('no'),
    null,
    TextCellValue('Sauce'),
    TextCellValue('0-1'),
    TextCellValue('no'),
    TextCellValue('Ketchup'),
    TextCellValue('no'),
    TextCellValue('Mayo+100'),
    TextCellValue('no'),
    TextCellValue('Portion'),
    TextCellValue('1-1'),
    TextCellValue('yes'),
    TextCellValue('Small'),
    TextCellValue('20'),
    TextCellValue('Large+500'),
    TextCellValue('15'),
  ]);

  // Notes sheet explaining each column, especially the option-group blocks
  final notes = excel['Notes'];
  for (final row in [
    ['COLUMN', 'DESCRIPTION', 'EXAMPLE / ACCEPTED VALUES'],
    ['name', 'Item name (required)', 'Jollof Rice'],
    ['price', 'Base price in Naira, no symbol (required)', '2500'],
    ['category', 'Menu section heading (e.g. Meals, Drinks)', 'Meals'],
    ['description', 'Optional short description', 'Party-style jollof'],
    ['prep_minutes', '0 = ready immediately. Any positive number = kitchen prep time.', '15'],
    ['requires_acceptance', 'yes / no / leave blank to follow your merchant setting', 'no'],
    ['track_stock', 'yes / no. Turned on automatically if any variant option below has a stock number.', 'no'],
    ['stock_quantity', 'Starting stock count. Only used when track_stock=yes and the item has no variant groups.', '50'],
    [],
    ['OPTION GROUP COLUMNS', '', ''],
    [
      '',
      'Each option group is a block of columns, not one cell. Add another group by repeating the '
          'same block of columns right after the previous one.',
      '',
    ],
    ['option_group', 'The label shown to the customer. Starts a new group block.', 'Sauce'],
    ['min_max', 'Selection limits as min-max. Blank or invalid defaults to 0-1.', '0-1  =  pick 0 or 1'],
    ['is_variant', 'yes / no. Marks the group as a variant axis (enables per-option stock and price).', 'no'],
    ['option', 'One option in the group. Append +number for a price delta.', 'Mayo+100  =  +₦100'],
    [
      'stock',
      'A number sets that option\'s starting stock (only used when is_variant=yes). '
          '"no" or blank means not tracked.',
      '20',
    ],
    [
      '',
      'Repeat the option/stock pair for every option in the group, then start the next '
          'option_group column right after the last pair.',
      '',
    ],
  ]) {
    notes.appendRow(row.map((c) => c.isEmpty ? null : TextCellValue(c)).toList());
  }

  return Uint8List.fromList(excel.encode()!);
}

/// Reads an .xlsx or .csv file into menu rows. The first row must be a header.
MenuSheetResult parseMenuSheet(Uint8List bytes, String fileName) {
  final lower = fileName.toLowerCase();
  try {
    if (lower.endsWith('.csv')) {
      // Excel saves CSV files with a byte-order mark, which would hide the first header name.
      final text = utf8.decode(bytes, allowMalformed: true).replaceFirst('﻿', '');
      return _parseTable(_splitCsv(text));
    }
    if (lower.endsWith('.xlsx')) {
      return _parseTable(_readXlsx(bytes));
    }
  } catch (_) {
    return const MenuSheetResult.failed('Could not read this file. Check that it is not damaged.');
  }
  return const MenuSheetResult.failed('Choose an .xlsx or .csv file.');
}

List<List<String>> _readXlsx(Uint8List bytes) {
  final excel = Excel.decodeBytes(bytes);
  if (excel.tables.isEmpty) return const [];
  final sheet = excel.tables.values.first;
  return [
    for (final row in sheet.rows)
      [for (final cell in row) cell?.value?.toString().trim() ?? ''],
  ];
}

MenuSheetResult _parseTable(List<List<String>> table) {
  if (table.isEmpty) {
    return const MenuSheetResult.failed('The sheet is empty.');
  }

  final header = [for (final h in table.first) h.toLowerCase().trim().replaceAll(' ', '_')];
  int col(String name) => header.indexOf(name);
  if (col('name') < 0 || col('price') < 0) {
    return const MenuSheetResult.failed(
      'The first row needs "name" and "price" columns. Download the template to see the layout.',
    );
  }

  String cell(List<String> row, String name) {
    final i = col(name);
    return i >= 0 && i < row.length ? row[i].trim() : '';
  }

  final groupStartCols = [
    for (var i = 0; i < header.length; i++) if (header[i] == 'option_group') i,
  ];

  final rows = <MenuSheetRow>[];
  for (final row in table.skip(1)) {
    final name = cell(row, 'name');
    final price = cell(row, 'price');
    if (name.isEmpty && price.isEmpty) continue;

    final prepText = cell(row, 'prep_minutes');
    final prep = int.tryParse(prepText) ?? double.tryParse(prepText)?.round() ?? 0;

    final (groups, variants) = _parseOptionGroupColumns(groupStartCols, header, row);
    final hasVariantStock = variants.any((v) => v.stockQuantity != null);

    rows.add(MenuSheetRow(
      name: name,
      price: price,
      category: cell(row, 'category'),
      description: cell(row, 'description'),
      prepMinutes: prep,
      requiresAcceptance: _yesNo(cell(row, 'requires_acceptance')),
      trackStock: (_yesNo(cell(row, 'track_stock')) ?? false) || hasVariantStock,
      stockQuantity: int.tryParse(cell(row, 'stock_quantity')),
      groups: groups,
      variants: variants,
    ));
  }

  if (rows.isEmpty) {
    return const MenuSheetResult.failed('No items found below the header row.');
  }
  return MenuSheetResult.ok(rows);
}

/// Parses the repeating option-group column blocks for one row.
///
/// [groupStartCols] are the header indices where an `option_group` column begins a new block.
/// Each block runs `option_group, min_max, is_variant`, then as many `option, stock` column
/// pairs as the group has options, up to the next block's start (or the end of the row).
///
/// Only variant-axis groups carry stock: each of their options becomes its own single-option
/// variant, with the typed stock number as its starting stock. Stock typed against a non-variant
/// option has nowhere to go in the data model and is ignored.
(List<MenuItemOptionGroup>, List<MenuItemVariant>) _parseOptionGroupColumns(
  List<int> groupStartCols,
  List<String> header,
  List<String> row,
) {
  if (groupStartCols.isEmpty) return (const [], const []);

  String cellAt(int i) => i >= 0 && i < row.length ? row[i].trim() : '';

  int nextId = -1;
  int newId() => nextId--;

  final groups = <MenuItemOptionGroup>[];
  final variants = <MenuItemVariant>[];

  for (var bi = 0; bi < groupStartCols.length; bi++) {
    final start = groupStartCols[bi];
    final end = bi + 1 < groupStartCols.length ? groupStartCols[bi + 1] : header.length;

    final name = cellAt(start);
    if (name.isEmpty) continue;

    var minSelect = 0;
    var maxSelect = 1;
    final rangeParts = cellAt(start + 1).split('-');
    if (rangeParts.length == 2) {
      minSelect = int.tryParse(rangeParts[0].trim()) ?? 0;
      maxSelect = int.tryParse(rangeParts[1].trim()) ?? 1;
    }

    final isVariant = _yesNo(cellAt(start + 2)) ?? false;

    final options = <MenuItemOption>[];
    final stockByOptionId = <int, int?>{};
    for (var i = start + 3; i + 1 < end; i += 2) {
      // Prices may be written with thousands separators ("+1,500"); the comma is not part of
      // the number.
      final optCell = cellAt(i).replaceAllMapped(RegExp(r'\+(\d{1,3}),(\d{3})(?!\d)'), (m) => '+${m[1]}${m[2]}');
      if (optCell.isEmpty) continue;

      // "Mayo+100" is an option with a price. A "+" followed by text is part of the name
      // ("Extra+Cheese").
      final plusIdx = optCell.lastIndexOf('+');
      final price = plusIdx > 0 ? double.tryParse(optCell.substring(plusIdx + 1).trim()) : null;
      final optName = price != null ? optCell.substring(0, plusIdx).trim() : optCell;
      if (optName.isEmpty) continue;

      final optionId = newId();
      options.add(MenuItemOption(id: optionId, name: optName, priceDelta: price ?? 0.0));
      stockByOptionId[optionId] = int.tryParse(cellAt(i + 1));
    }

    if (options.isEmpty) continue;

    groups.add(MenuItemOptionGroup(
      id: newId(),
      name: name,
      minSelect: minSelect,
      maxSelect: maxSelect,
      isVariantAxis: isVariant,
      sortOrder: groups.length,
      options: options,
    ));

    if (isVariant) {
      for (final opt in options) {
        variants.add(MenuItemVariant(
          id: newId(),
          optionIds: [opt.id],
          stockQuantity: stockByOptionId[opt.id],
        ));
      }
    }
  }

  return (groups, variants);
}

/// "yes"/"true"/"1" → true, "no"/"false"/"0" → false, anything else (including blank) → null.
bool? _yesNo(String value) {
  switch (value.toLowerCase()) {
    case 'yes':
    case 'true':
    case '1':
      return true;
    case 'no':
    case 'false':
    case '0':
      return false;
    default:
      return null;
  }
}

/// Splits CSV text into rows. Handles quoted fields with commas and doubled quotes. Fields must
/// not span lines.
List<List<String>> _splitCsv(String text) {
  final rows = <List<String>>[];
  for (final rawLine in const LineSplitter().convert(text)) {
    if (rawLine.trim().isEmpty) continue;
    final fields = <String>[];
    final buffer = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < rawLine.length; i++) {
      final ch = rawLine[i];
      if (inQuotes) {
        if (ch == '"' && i + 1 < rawLine.length && rawLine[i + 1] == '"') {
          buffer.write('"');
          i++;
        } else if (ch == '"') {
          inQuotes = false;
        } else {
          buffer.write(ch);
        }
      } else if (ch == '"') {
        inQuotes = true;
      } else if (ch == ',') {
        fields.add(buffer.toString().trim());
        buffer.clear();
      } else {
        buffer.write(ch);
      }
    }
    fields.add(buffer.toString().trim());
    rows.add(fields);
  }
  return rows;
}
