import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:merchant_app/services/menu_sheet.dart';

Uint8List _xlsxFrom(List<List<CellValue?>> rows) {
  final excel = Excel.createExcel();
  final sheet = excel[excel.getDefaultSheet() ?? 'Sheet1'];
  for (final row in rows) {
    sheet.appendRow(row);
  }
  return Uint8List.fromList(excel.encode()!);
}

Uint8List _csv(String text) => Uint8List.fromList(utf8.encode(text));

void main() {
  test('the template round-trips through the parser', () {
    final result = parseMenuSheet(buildMenuSheetTemplate(), menuSheetTemplateName);

    expect(result.error, isNull);
    expect(result.rows, hasLength(1));
    final row = result.rows.single;
    expect(row.name, 'Jollof Rice');
    expect(row.price, '2500');
    expect(row.category, 'Meals');
    expect(row.prepMinutes, 15);
    expect(row.requiresAcceptance, isFalse);
    expect(row.trackStock, isFalse);
  });

  test('xlsx reads yes/no and blank flags and numeric prices', () {
    final bytes = _xlsxFrom([
      [TextCellValue('Name'), TextCellValue('Price'), TextCellValue('Category'), TextCellValue('Prep Minutes'), TextCellValue('Requires Acceptance'), TextCellValue('Track Stock')],
      [TextCellValue('Chapman'), DoubleCellValue(1200.0), TextCellValue('Drinks'), IntCellValue(0), TextCellValue('yes'), TextCellValue('yes')],
      [TextCellValue('Water'), IntCellValue(300), TextCellValue('Drinks'), IntCellValue(0), TextCellValue(''), TextCellValue('no')],
    ]);

    final result = parseMenuSheet(bytes, 'menu.xlsx');

    expect(result.error, isNull);
    expect(result.rows, hasLength(2));
    expect(result.rows[0].price, '1200');
    expect(result.rows[0].prepMinutes, 0);
    expect(result.rows[0].requiresAcceptance, isTrue);
    expect(result.rows[0].trackStock, isTrue);
    expect(result.rows[1].price, '300');
    expect(result.rows[1].requiresAcceptance, isNull);
    expect(result.rows[1].trackStock, isFalse);
  });

  test('csv handles quoted commas and skips blank lines', () {
    final result = parseMenuSheet(
      _csv('name,price,category,description\n'
          '\n'
          '"Jollof Rice",2500,Meals,"Rice, pepper, and ""smoky"" flavour"\n'
          'Plantain,1000,Sides,\n'),
      'menu.csv',
    );

    expect(result.error, isNull);
    expect(result.rows, hasLength(2));
    expect(result.rows[0].name, 'Jollof Rice');
    expect(result.rows[0].description, 'Rice, pepper, and "smoky" flavour');
    expect(result.rows[1].name, 'Plantain');
    expect(result.rows[1].category, 'Sides');
  });

  test('a sheet without name and price columns is rejected', () {
    final result = parseMenuSheet(_csv('item,cost\nRice,2500\n'), 'menu.csv');

    expect(result.rows, isEmpty);
    expect(result.error, contains('"name" and "price"'));
  });

  test('a sheet with only a header is rejected', () {
    final result = parseMenuSheet(_csv('name,price\n'), 'menu.csv');

    expect(result.error, 'No items found below the header row.');
  });

  test('other file types are rejected', () {
    final result = parseMenuSheet(_csv('name,price\nRice,2500\n'), 'menu.pdf');

    expect(result.error, 'Choose an .xlsx or .csv file.');
  });

  test('a damaged xlsx reports a read error instead of throwing', () {
    final result = parseMenuSheet(Uint8List.fromList([1, 2, 3]), 'menu.xlsx');

    expect(result.error, 'Could not read this file. Check that it is not damaged.');
  });
}
