import 'dart:convert';
import 'dart:typed_data';
import 'package:excel/excel.dart';

const menuSheetTemplateName = 'caplog-menu-template.xlsx';

/// Column names the sheet must use, in template order. Matching ignores case and spaces.
const menuSheetColumns = [
  'name',
  'price',
  'category',
  'description',
  'prep_minutes',
  'requires_acceptance',
  'track_stock',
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

  const MenuSheetRow({
    required this.name,
    required this.price,
    required this.category,
    required this.description,
    required this.prepMinutes,
    required this.requiresAcceptance,
    required this.trackStock,
  });
}

class MenuSheetResult {
  final List<MenuSheetRow> rows;
  final String? error;

  const MenuSheetResult.ok(this.rows) : error = null;
  const MenuSheetResult.failed(this.error) : rows = const [];
}

/// Builds the Excel template merchants fill in before importing.
Uint8List buildMenuSheetTemplate() {
  final excel = Excel.createExcel();
  final sheetName = excel.getDefaultSheet() ?? 'Sheet1';
  final sheet = excel[sheetName];
  sheet.appendRow(menuSheetColumns.map((c) => TextCellValue(c)).toList());
  sheet.appendRow([
    TextCellValue('Jollof Rice'),
    IntCellValue(2500),
    TextCellValue('Meals'),
    TextCellValue('Party-style jollof'),
    IntCellValue(15),
    TextCellValue('no'),
    TextCellValue('no'),
  ]);
  return Uint8List.fromList(excel.encode()!);
}

/// Reads an .xlsx or .csv file into menu rows. The first row must be a header.
MenuSheetResult parseMenuSheet(Uint8List bytes, String fileName) {
  final lower = fileName.toLowerCase();
  try {
    if (lower.endsWith('.csv')) {
      return _parseTable(_splitCsv(utf8.decode(bytes, allowMalformed: true)));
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

  final rows = <MenuSheetRow>[];
  for (final row in table.skip(1)) {
    final name = cell(row, 'name');
    final price = cell(row, 'price');
    if (name.isEmpty && price.isEmpty) continue;

    final prepText = cell(row, 'prep_minutes');
    final prep = int.tryParse(prepText) ?? double.tryParse(prepText)?.round() ?? 0;

    rows.add(MenuSheetRow(
      name: name,
      price: price,
      category: cell(row, 'category'),
      description: cell(row, 'description'),
      prepMinutes: prep,
      requiresAcceptance: _yesNo(cell(row, 'requires_acceptance')),
      trackStock: _yesNo(cell(row, 'track_stock')) ?? false,
    ));
  }

  if (rows.isEmpty) {
    return const MenuSheetResult.failed('No items found below the header row.');
  }
  return MenuSheetResult.ok(rows);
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
