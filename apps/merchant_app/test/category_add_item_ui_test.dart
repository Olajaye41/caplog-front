import 'dart:convert';
import 'dart:io';

import 'package:core/api_client.dart';
import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:core/models/item_schema.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:merchant_app/providers/item_schema_provider.dart';
import 'package:merchant_app/screens/menu_item_form_screen.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';

// Drives the real "Add Item" form for each live category. Only the network is faked: requests are
// recorded and answered like the server does. Schemas are the live category rules, copied read-only.

class _TestAuthStore extends AuthStore {
  _TestAuthStore() : super(AuthRepository.instance);

  @override
  String? get token => 'test-token';
}

class _Req {
  final String method, path;
  final Map<String, dynamic> body;
  const _Req(this.method, this.path, this.body);
}

class _RecordingHttpClient extends http.BaseClient {
  final List<_Req> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    Map<String, dynamic> body = {};
    if (request is http.MultipartRequest) {
      body = {...request.fields, 'files': request.files.map((f) => f.field).toList()};
    } else if (request is http.Request && request.body.isNotEmpty) {
      body = jsonDecode(request.body) as Map<String, dynamic>;
    }
    requests.add(_Req(request.method, request.url.path, body));

    Map<String, dynamic> reply = {'item': {'id': 7}};
    if (request.url.path.endsWith('/option-groups')) {
      final sent = (body['groups'] as List?) ?? [];
      // Same rule as the server: a variant axis must pick exactly one option.
      final badAxis = sent.cast<Map>().any((g) =>
          g['is_variant_axis'] == true && (g['min_select'] != 1 || g['max_select'] != 1));
      if (badAxis) {
        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode({
            'message': 'Variant axis groups must have min_select and max_select equal to 1.',
          }))),
          422,
          headers: {'content-type': 'application/json'},
        );
      }
      reply = {
        'item': {
          'id': 7,
          'option_groups': sent.asMap().entries.map((g) {
            final opts = ((g.value as Map)['options'] as List?) ?? [];
            return {
              'sort_order': g.key,
              'options': opts.asMap().entries.map((o) => {'id': 100 + o.key, 'sort_order': o.key}).toList(),
            };
          }).toList(),
        },
      };
    }
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(reply))),
      200,
      headers: {'content-type': 'application/json'},
    );
  }

  Iterable<_Req> where(bool Function(_Req) test) => requests.where(test);
}

final Map<String, dynamic> _liveSchemas = jsonDecode(
  File('test/fixtures/live_category_schemas.json').readAsStringSync(),
) as Map<String, dynamic>;

/// A merchant whose only category is [slug], so the item form uses that category's live rules.
ItemSchemaProvider _providerFor(String slug) {
  final schema = ItemSchema.fromJson(Map<String, dynamic>.from(_liveSchemas[slug] as Map));
  final provider = ItemSchemaProvider()..setSchemaForTesting(schema);
  provider.setCategoriesForTesting([
    ItemSchemaCategory(id: 1, slug: slug, name: slug, isPrimary: true, schema: schema),
  ]);
  return provider;
}

Widget _app(ItemSchemaProvider provider, ApiClient api) {
  final providers = <SingleChildWidget>[
    ChangeNotifierProvider<AuthStore>.value(value: _TestAuthStore()),
    ChangeNotifierProvider<ItemSchemaProvider>.value(value: provider),
  ];
  return MultiProvider(
    providers: providers,
    child: MaterialApp(
      home: Builder(
        builder: (context) => ElevatedButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => MultiProvider(
                providers: providers,
                child: MenuItemFormScreen(apiClient: api),
              ),
            ),
          ),
          child: const Text('Open'),
        ),
      ),
    ),
  );
}

Future<_RecordingHttpClient> _openAddItem(WidgetTester tester, String slug) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  GoogleFonts.config.allowRuntimeFetching = false;

  final http = _RecordingHttpClient();
  final api = ApiClient(baseUrl: 'https://example.test', authToken: 'tok', client: http);
  await tester.pumpWidget(_app(_providerFor(slug), api));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  return http;
}

Finder _labelled(String label) =>
    find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == label);

Finder _hinted(String hint) =>
    find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == hint);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, Finder finder, String text) async {
  await tester.ensureVisible(finder);
  await tester.enterText(finder, text);
  await tester.pumpAndSettle();
}

Future<void> _basics(WidgetTester tester, {required String name, required String price, required String category}) async {
  await _type(tester, _labelled('Item Name'), name);
  await _type(tester, _labelled('Price'), price);
  await _type(tester, _labelled('Category'), category);
}

Future<void> _save(WidgetTester tester) async {
  await _tap(tester, find.text('Save Changes'));
}

_Req _create(_RecordingHttpClient http) => http.requests.firstWhere((r) => r.method == 'POST');

void main() {
  group('Food & drinks', () {
    testWidgets('prep time is on by default, and the item form saves with the category templates',
        (tester) async {
      final http = await _openAddItem(tester, 'food-drinks');

      expect(find.text('Kitchen needs time to prepare this item'), findsOneWidget);
      await _basics(tester, name: 'Chicken Wrap', price: '3500', category: 'Meals');
      await _save(tester);

      final create = _create(http);
      expect(create.body['requires_prep'], '1');
      expect(create.body['prep_time_minutes'], '15');
      final groups = http.requests.singleWhere((r) => r.path.endsWith('/option-groups')).body['groups'] as List;
      expect(groups.map((g) => g['name']), containsAll(['Protein', 'Extras']));
      // Food has no variant stock, so no variant request is sent.
      expect(http.where((r) => r.path.endsWith('/variants')), isEmpty);
      expect(find.text('Track stock'), findsNothing);
    });

    testWidgets('prep time can be turned off, acceptance can be set, and a custom option group is saved',
        (tester) async {
      final http = await _openAddItem(tester, 'food-drinks');

      await _basics(tester, name: 'Water', price: '300', category: 'Drinks');
      await _tap(tester, find.text('Requires Prep Time'));
      expect(find.text('Ready immediately — no kitchen prep'), findsOneWidget);
      await _tap(tester, find.text('Require order acceptance'));

      // A custom group with two priced options; the first is the default; up to two can be chosen.
      await _tap(tester, find.text('Add Group'));
      await _type(tester, _labelled('Group Name').last, 'Sauce');
      await _tap(tester, find.text('Add Sauce'));
      await _type(tester, _hinted('Option name (e.g. M)').last, 'Ketchup');
      await _type(tester, _hinted('0').last, '100');
      await _tap(tester, find.text('Add Sauce'));
      await _type(tester, _hinted('Option name (e.g. M)').last, 'Mayo');
      await _type(tester, _hinted('0').last, '150');

      await _tap(tester, find.text('Pick 1').last);
      await _tap(tester, find.text('Pick up to 2').last);

      final stars = find.byTooltip('Make default');
      await _tap(tester, stars.at(stars.evaluate().length - 2));

      await _save(tester);

      final create = _create(http);
      expect(create.body['requires_prep'], '0');
      expect(create.body['prep_time_minutes'], '0');
      expect(create.body['requires_acceptance'], '1');

      final groups = http.requests.singleWhere((r) => r.path.endsWith('/option-groups')).body['groups'] as List;
      final sauce = groups.firstWhere((g) => g['name'] == 'Sauce') as Map;
      expect(sauce['max_select'], 2);
      final options = (sauce['options'] as List).cast<Map>();
      expect(options.map((o) => o['name']), ['Ketchup', 'Mayo']);
      expect(options.map((o) => o['price_delta']), [100, 150]);
      expect(options.map((o) => o['is_default']), [true, false]);
    });
  });

  group('Pharmacy', () {
    testWidgets('prescription, required NAFDAC number, optional dosage, and bulk stock across pack sizes',
        (tester) async {
      final http = await _openAddItem(tester, 'pharmacy');

      await _basics(tester, name: 'Amoxil', price: '1200', category: 'Drugs');
      await _tap(tester, find.text('Requires prescription'));

      // The required NAFDAC number blocks the save until it is filled in.
      await _save(tester);
      expect(find.text('NAFDAC Reg. No. is required'), findsWidgets);
      expect(http.requests, isEmpty);

      await _type(tester, _labelled('NAFDAC Reg. No.'), 'A4-0218L');
      await _type(tester, _labelled('Dosage'), '250mg');

      // Pack size is a variant axis, so stock is set per pack size. Tracking is on by default.
      await _tap(tester, find.text('Bulk Stock'));
      await _type(tester, find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == 'Stock Quantity'), '20');
      await _tap(tester, find.text('Apply to All'));

      await _save(tester);

      final create = _create(http);
      expect(create.body['metadata[requires_prescription]'], '1');
      expect(create.body['metadata[attributes][nafdac_reg_no]'], 'A4-0218L');
      expect(create.body['metadata[attributes][dosage]'], '250mg');

      final variants = http.requests.singleWhere((r) => r.path.endsWith('/variants')).body;
      expect(variants['track_stock'], true);
      final axis = http.requests
          .singleWhere((r) => r.path.endsWith('/option-groups'))
          .body['groups'] as List;
      final packSize = axis.firstWhere((g) => g['name'] == 'Pack size') as Map;
      expect(packSize['is_variant_axis'], true);
      expect(packSize['min_select'], 1);
      expect(packSize['max_select'], 1);

      final rows = (variants['variants'] as List).cast<Map>();
      expect(rows, hasLength(3));
      expect(rows.map((r) => r['stock_quantity']), everyElement(20));
    });
  });

  group('Grocery', () {
    testWidgets('optional brand, per-size stock, and a price override on one size', (tester) async {
      final http = await _openAddItem(tester, 'grocery');

      await _basics(tester, name: 'Rice', price: '1000', category: 'Grains');
      await _type(tester, _labelled('Brand'), 'Dangote');

      await _tap(tester, find.text('Bulk Stock'));
      await _type(tester, find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == 'Stock Quantity'), '10');
      await _tap(tester, find.text('Apply to All'));

      // The first size (500g) gets its own price.
      await _type(tester, find.byWidgetPredicate((w) => w is TextField && w.decoration?.prefixText == '₦').first, '1500');

      await _save(tester);

      final create = _create(http);
      expect(create.body['metadata[attributes][brand]'], 'Dangote');

      final rows = (http.requests.singleWhere((r) => r.path.endsWith('/variants')).body['variants'] as List).cast<Map>();
      expect(rows, hasLength(4));
      expect(rows.map((r) => r['stock_quantity']), everyElement(10));
      expect(rows.first['price_override'], 1500);
      expect(rows.skip(1).map((r) => r['price_override']), everyElement(isNull));
    });
  });

  group('Stock tracking', () {
    testWidgets('tracking is on by default, and locked on for categories that require stock', (tester) async {
      await _openAddItem(tester, 'grocery');
      expect(find.text('Stock is counted for this item'), findsOneWidget);
    });

    testWidgets('a tracked size with a blank count is not saved; turning tracking off saves it', (tester) async {
      final http = await _openAddItem(tester, 'grocery');

      await _basics(tester, name: 'Rice', price: '1000', category: 'Grains');
      await _save(tester);

      expect(find.text('Enter a stock count for every combination, or turn off Track stock.'), findsOneWidget);
      expect(http.requests, isEmpty);

      await _tap(tester, find.text('Track stock'));
      await _save(tester);

      final variants = http.requests.singleWhere((r) => r.path.endsWith('/variants')).body;
      expect(variants['track_stock'], false);
    });

    testWidgets('removing a size that has stock asks first, and Keep leaves it in place', (tester) async {
      await _openAddItem(tester, 'grocery');
      await _basics(tester, name: 'Rice', price: '1000', category: 'Grains');
      await _tap(tester, find.text('Bulk Stock'));
      await _type(tester, find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == 'Stock Quantity'), '10');
      await _tap(tester, find.text('Apply to All'));

      expect(find.text('Options (4)'), findsOneWidget);
      await _tap(tester, find.byIcon(Icons.close_rounded).first);
      expect(find.text('Remove stock too?'), findsOneWidget);

      await _tap(tester, find.text('Keep'));
      expect(find.text('Options (4)'), findsOneWidget);

      await _tap(tester, find.byIcon(Icons.close_rounded).first);
      await _tap(tester, find.text('Remove'));
      expect(find.text('Options (3)'), findsOneWidget);
    });

    testWidgets('an option price and a variant price override can be set together', (tester) async {
      final http = await _openAddItem(tester, 'grocery');
      await _basics(tester, name: 'Rice', price: '1000', category: 'Grains');
      await _tap(tester, find.text('Bulk Stock'));
      await _type(tester, find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == 'Stock Quantity'), '10');
      await _tap(tester, find.text('Apply to All'));

      // The 500g size costs 500 more: the grid shows base plus that delta for it.
      await _type(tester, _hinted('0').first, '500');
      final shown = tester.widgetList<EditableText>(find.byType(EditableText)).map((e) => e.controller.text);
      expect(shown, contains('1500'));

      // The 1kg size gets an explicit price instead.
      await _type(tester, find.byWidgetPredicate((w) => w is TextField && w.decoration?.prefixText == '₦').at(1), '2800');
      await _save(tester);

      final groups = http.requests.singleWhere((r) => r.path.endsWith('/option-groups')).body['groups'] as List;
      final size = groups.first as Map;
      expect((size['options'] as List).first['price_delta'], 500);

      final rows = (http.requests.singleWhere((r) => r.path.endsWith('/variants')).body['variants'] as List).cast<Map>();
      expect(rows[0]['price_override'], isNull);
      expect(rows[1]['price_override'], 2800);
    });
  });

  group('Fashion', () {
    testWidgets('size and colour axes are required, stock per combination is required, and a photo is needed',
        (tester) async {
      final http = await _openAddItem(tester, 'fashion');

      await _basics(tester, name: 'Denim Jacket', price: '18000', category: 'Outerwear');
      await _type(tester, _labelled('Brand'), 'Zara');
      await _type(tester, _labelled('Material'), 'Cotton');

      // Size and colour come from the category, and stock is required for every combination.
      expect(find.text('Size'), findsWidgets);
      expect(find.text('Colour'), findsWidgets);
      expect(find.text('Stock per combination is required for this category'), findsOneWidget);

      await _save(tester);

      expect(find.text('This category needs an item photo.'), findsOneWidget);
      expect(http.requests, isEmpty);
    });
  });
}
