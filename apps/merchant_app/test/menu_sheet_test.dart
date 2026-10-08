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
  test('CSV with a byte-order mark, thousands separators and a plus sign inside a name', () {
    final result = parseMenuSheet(
      _csv('﻿name,price,option_group,min_max,is_variant,option,stock,option,stock,option,stock\n'
          'Jollof,2500,Extras,0-3,no,"Plantain+1,500",no,Extra+Cheese,no,Mayo+100,no\n'),
      'menu.csv',
    );

    expect(result.error, isNull);
    final options = result.rows.single.groups.single.options;
    expect(options.map((o) => o.name), ['Plantain', 'Extra+Cheese', 'Mayo']);
    expect(options.map((o) => o.priceDelta), [1500, 0, 100]);
  });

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
    // track_stock was "no" in the sheet, but Portion's variant options carry stock numbers, so
    // tracking turns on automatically.
    expect(row.trackStock, isTrue);
    expect(row.groups, hasLength(2));
    expect(row.groups[0].name, 'Sauce');
    expect(row.groups[0].isVariantAxis, isFalse);
    expect(row.groups[0].options, hasLength(2));
    expect(row.groups[0].options[0].name, 'Ketchup');
    expect(row.groups[0].options[1].name, 'Mayo');
    expect(row.groups[0].options[1].priceDelta, 100);
    expect(row.groups[1].name, 'Portion');
    expect(row.groups[1].isVariantAxis, isTrue);
    expect(row.groups[1].minSelect, 1);
    expect(row.groups[1].maxSelect, 1);
    expect(row.groups[1].options[0].name, 'Small');
    expect(row.groups[1].options[1].name, 'Large');
    expect(row.groups[1].options[1].priceDelta, 500);
    expect(row.variants, hasLength(2));
    expect(row.variants[0].stockQuantity, 20);
    expect(row.variants[1].stockQuantity, 15);
    expect(row.variants[0].optionIds.single, row.groups[1].options[0].id);
    expect(row.variants[1].optionIds.single, row.groups[1].options[1].id);
  });

  test('option group columns parse groups, variants, price deltas, and selection ranges', () {
    final bytes = _xlsxFrom([
      [
        TextCellValue('Name'), TextCellValue('Price'),
        TextCellValue('option_group'), TextCellValue('min_max'), TextCellValue('is_variant'),
        TextCellValue('option'), TextCellValue('stock'), TextCellValue('option'), TextCellValue('stock'),
        TextCellValue('option_group'), TextCellValue('min_max'), TextCellValue('is_variant'),
        TextCellValue('option'), TextCellValue('stock'), TextCellValue('option'), TextCellValue('stock'),
      ],
      [
        TextCellValue('Burger'), IntCellValue(3000),
        TextCellValue('Extras'), TextCellValue('0-3'), TextCellValue('no'),
        TextCellValue('Cheese+200'), TextCellValue('no'), TextCellValue('Bacon+400'), TextCellValue('no'),
        TextCellValue('Size'), TextCellValue('1-1'), TextCellValue('yes'),
        TextCellValue('Regular'), TextCellValue('30'), TextCellValue('Large+800'), TextCellValue('10'),
      ],
    ]);
    final result = parseMenuSheet(bytes, 'menu.xlsx');
    expect(result.error, isNull);
    final row = result.rows.single;
    expect(row.groups, hasLength(2));
    final extras = row.groups[0];
    expect(extras.name, 'Extras');
    expect(extras.isVariantAxis, isFalse);
    expect(extras.minSelect, 0);
    expect(extras.maxSelect, 3);
    expect(extras.options[0].name, 'Cheese');
    expect(extras.options[0].priceDelta, 200);
    expect(extras.options[1].name, 'Bacon');
    expect(extras.options[1].priceDelta, 400);
    final size = row.groups[1];
    expect(size.name, 'Size');
    expect(size.isVariantAxis, isTrue);
    expect(size.minSelect, 1);
    expect(size.maxSelect, 1);
    expect(size.options[0].name, 'Regular');
    expect(size.options[0].priceDelta, 0);
    expect(size.options[1].name, 'Large');
    expect(size.options[1].priceDelta, 800);
    // Only the variant-axis group (Size) produces variants; Extras has no stock column meaning.
    expect(row.variants, hasLength(2));
    expect(row.variants[0].stockQuantity, 30);
    expect(row.variants[1].stockQuantity, 10);
  });

  test('blank option_group cell produces empty groups list', () {
    final bytes = _xlsxFrom([
      [
        TextCellValue('Name'), TextCellValue('Price'),
        TextCellValue('option_group'), TextCellValue('min_max'), TextCellValue('is_variant'),
        TextCellValue('option'), TextCellValue('stock'),
      ],
      [TextCellValue('Water'), IntCellValue(300), TextCellValue(''), TextCellValue(''), TextCellValue(''), TextCellValue(''), TextCellValue('')],
    ]);
    final result = parseMenuSheet(bytes, 'menu.xlsx');
    expect(result.error, isNull);
    expect(result.rows.single.groups, isEmpty);
    expect(result.rows.single.variants, isEmpty);
  });

  test('decimal price deltas parse correctly', () {
    final bytes = _xlsxFrom([
      [
        TextCellValue('Name'), TextCellValue('Price'),
        TextCellValue('option_group'), TextCellValue('min_max'), TextCellValue('is_variant'),
        TextCellValue('option'), TextCellValue('stock'), TextCellValue('option'), TextCellValue('stock'),
        TextCellValue('option'), TextCellValue('stock'),
      ],
      [
        TextCellValue('Coffee'), IntCellValue(1500),
        TextCellValue('Milk'), TextCellValue('0-1'), TextCellValue('no'),
        TextCellValue('Oat+150.5'), TextCellValue('no'), TextCellValue('Almond+200.0'), TextCellValue('no'),
        TextCellValue('None'), TextCellValue('no'),
      ],
    ]);
    final result = parseMenuSheet(bytes, 'menu.xlsx');
    expect(result.error, isNull);
    final row = result.rows.single;
    expect(row.groups, hasLength(1));
    expect(row.groups[0].options[0].priceDelta, 150.5);
    expect(row.groups[0].options[1].priceDelta, 200.0);
    expect(row.groups[0].options[2].priceDelta, 0.0);
    expect(row.groups[0].options[2].name, 'None');
  });

  test('two variant-axis groups each produce their own variants', () {
    final bytes = _xlsxFrom([
      [
        TextCellValue('Name'), TextCellValue('Price'),
        TextCellValue('option_group'), TextCellValue('min_max'), TextCellValue('is_variant'),
        TextCellValue('option'), TextCellValue('stock'), TextCellValue('option'), TextCellValue('stock'),
        TextCellValue('option'), TextCellValue('stock'), TextCellValue('option'), TextCellValue('stock'),
        TextCellValue('option_group'), TextCellValue('min_max'), TextCellValue('is_variant'),
        TextCellValue('option'), TextCellValue('stock'), TextCellValue('option'), TextCellValue('stock'),
        TextCellValue('option'), TextCellValue('stock'),
      ],
      [
        TextCellValue('Shirt'), IntCellValue(4000),
        TextCellValue('Size'), TextCellValue('1-1'), TextCellValue('yes'),
        TextCellValue('S'), TextCellValue('5'), TextCellValue('M'), TextCellValue('5'),
        TextCellValue('L'), TextCellValue('5'), TextCellValue('XL'), TextCellValue('5'),
        TextCellValue('Color'), TextCellValue('1-1'), TextCellValue('yes'),
        TextCellValue('Red'), TextCellValue('3'), TextCellValue('Blue'), TextCellValue('3'),
        TextCellValue('Black'), TextCellValue('3'),
      ],
    ]);
    final result = parseMenuSheet(bytes, 'menu.xlsx');
    expect(result.error, isNull);
    final row = result.rows.single;
    expect(row.groups, hasLength(2));
    expect(row.groups.every((g) => g.isVariantAxis), isTrue);
    expect(row.groups[0].options, hasLength(4));
    expect(row.groups[1].options, hasLength(3));
    expect(row.variants, hasLength(7));
  });

  test('a group with no options is skipped', () {
    final bytes = _xlsxFrom([
      [
        TextCellValue('Name'), TextCellValue('Price'),
        TextCellValue('option_group'), TextCellValue('min_max'), TextCellValue('is_variant'),
        TextCellValue('option'), TextCellValue('stock'),
        TextCellValue('option_group'), TextCellValue('min_max'), TextCellValue('is_variant'),
        TextCellValue('option'), TextCellValue('stock'), TextCellValue('option'), TextCellValue('stock'),
      ],
      [
        TextCellValue('Pizza'), IntCellValue(5000),
        TextCellValue('EmptyGroup'), TextCellValue('0-1'), TextCellValue('no'), TextCellValue(''), TextCellValue(''),
        TextCellValue('RealGroup'), TextCellValue('0-1'), TextCellValue('no'),
        TextCellValue('Thin'), TextCellValue('no'), TextCellValue('Thick'), TextCellValue('no'),
      ],
    ]);
    final result = parseMenuSheet(bytes, 'menu.xlsx');
    expect(result.error, isNull);
    final row = result.rows.single;
    expect(row.groups, hasLength(1));
    expect(row.groups[0].name, 'RealGroup');
  });

  test('stock typed against a non-variant option is ignored, not an error', () {
    final bytes = _xlsxFrom([
      [
        TextCellValue('Name'), TextCellValue('Price'),
        TextCellValue('option_group'), TextCellValue('min_max'), TextCellValue('is_variant'),
        TextCellValue('option'), TextCellValue('stock'),
      ],
      [
        TextCellValue('Jollof'), IntCellValue(2500),
        TextCellValue('Sauce'), TextCellValue('0-1'), TextCellValue('no'),
        TextCellValue('Ketchup'), TextCellValue('25'),
      ],
    ]);
    final result = parseMenuSheet(bytes, 'menu.xlsx');
    expect(result.error, isNull);
    final row = result.rows.single;
    expect(row.groups.single.isVariantAxis, isFalse);
    expect(row.variants, isEmpty);
    expect(row.trackStock, isFalse);
  });

  test('csv with a quoted option field containing a comma parses correctly', () {
    final result = parseMenuSheet(
      _csv('name,price,option_group,min_max,is_variant,option,stock,option,stock\n'
          '"Jollof",2500,Sauce,0-1,no,"Ketchup, Classic",no,Mayo+100,no\n'),
      'menu.csv',
    );
    expect(result.error, isNull);
    final row = result.rows.single;
    expect(row.groups, hasLength(1));
    expect(row.groups[0].name, 'Sauce');
    expect(row.groups[0].options, hasLength(2));
    expect(row.groups[0].options[0].name, 'Ketchup, Classic');
  });

  test('sheet without option-group columns still parses successfully', () {
    final bytes = _xlsxFrom([
      [TextCellValue('Name'), TextCellValue('Price'), TextCellValue('Category')],
      [TextCellValue('Yam'), IntCellValue(1800), TextCellValue('Sides')],
    ]);
    final result = parseMenuSheet(bytes, 'menu.xlsx');
    expect(result.error, isNull);
    expect(result.rows.single.groups, isEmpty);
    expect(result.rows.single.variants, isEmpty);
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
