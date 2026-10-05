import 'dart:convert';
import 'dart:io';
import 'package:core/api_client.dart';
import 'package:core/models/menu_item_option.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:merchant_app/screens/menu_manager_screen.dart';
import 'package:merchant_app/widgets/option_groups_editor.dart';
import 'package:merchant_app/widgets/variant_stock_grid.dart';

/// Records every request and answers `/merchant/menu` differently for the archived filter.
class _FakeHttp extends http.BaseClient {
  final List<Map<String, dynamic>> requests = [];
  final List<Map<String, dynamic>> menu;
  final List<Map<String, dynamic>> archived;

  _FakeHttp({required this.menu, this.archived = const []});

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = request is http.Request ? request.body : '';
    requests.add({
      'method': request.method,
      'path': request.url.path,
      'query': request.url.query,
      'body': body.isNotEmpty ? jsonDecode(body) : null,
    });

    Object payload = {'success': true};
    if (request.method == 'GET' && request.url.path == '/merchant/menu') {
      payload = {'menu': request.url.queryParameters['filter'] == 'archived' ? archived : menu};
    }
    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(payload))),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}

Map<String, dynamic> _variantItem({required int s, required int m}) => {
      'id': 1,
      'merchant_id': 10,
      'name': 'Classic Tee',
      'price': 8000.0,
      'category': 'Apparel',
      'is_available': true,
      'has_options': true,
      'track_stock': true,
      'low_stock': s <= 3 || m <= 3,
      'needs_attention': false,
      'option_groups': [
        {
          'id': 101,
          'name': 'Size',
          'min_select': 1,
          'max_select': 1,
          'is_variant_axis': true,
          'options': [
            {'id': 1001, 'name': 'S', 'price_delta': 0.0, 'is_available': true},
            {'id': 1002, 'name': 'M', 'price_delta': 0.0, 'is_available': true},
          ]
        }
      ],
      'variants': [
        {'id': 501, 'option_ids': [1001], 'stock_quantity': s, 'is_available': true},
        {'id': 502, 'option_ids': [1002], 'stock_quantity': m, 'is_available': true},
      ],
    };

Map<String, dynamic> _simpleTrackedItem({required int stock}) => {
      'id': 2,
      'merchant_id': 10,
      'name': 'Candle',
      'price': 5000.0,
      'category': 'Home',
      'is_available': true,
      'track_stock': true,
      'stock_quantity': stock,
      'low_stock': stock <= 3,
      'stock_left': stock <= 3 ? stock : null,
      'needs_attention': false,
      'option_groups': [],
      'variants': [],
    };

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  void setLargeViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  Future<_FakeHttp> pump(
    WidgetTester tester, {
    required List<Map<String, dynamic>> menu,
    List<Map<String, dynamic>> archived = const [],
  }) async {
    setLargeViewport(tester);
    final fake = _FakeHttp(menu: menu, archived: archived);
    final api = ApiClient(baseUrl: 'https://example.test', authToken: 't', client: fake);
    await tester.pumpWidget(MaterialApp(home: MenuManagerScreen(apiClient: api)));
    await tester.pumpAndSettle();
    return fake;
  }

  Map<String, dynamic> lastStockRequest(_FakeHttp fake) =>
      fake.requests.lastWhere((r) => r['path'].toString().endsWith('/stock'));

  testWidgets('"Set Quantity" sends the difference from what is on hand, not the typed number',
      (tester) async {
    final fake = await pump(tester, menu: [_variantItem(s: 10, m: 40)]);

    await tester.tap(find.text('Stock'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Set Quantity'));
    await tester.pumpAndSettle();

    // Pre-filled with the 10 on hand; bring it to 12.
    await tester.tap(find.byIcon(Icons.add_circle_outline_rounded));
    await tester.tap(find.byIcon(Icons.add_circle_outline_rounded));
    await tester.pump();
    await tester.tap(find.text('Update Stock'));
    await tester.pumpAndSettle();

    final req = lastStockRequest(fake);
    expect(req['body']['type'], 'adjust');
    expect(req['body']['variant_id'], 501);
    expect(req['body']['quantity'], 2); // 12 - 10, so stock becomes 12 and not 22
  });

  testWidgets('"Set Quantity" can lower stock', (tester) async {
    final fake = await pump(tester, menu: [_variantItem(s: 10, m: 40)]);

    await tester.tap(find.text('Stock'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Set Quantity'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.remove_circle_outline_rounded));
    await tester.pump();
    await tester.tap(find.text('Update Stock'));
    await tester.pumpAndSettle();

    expect(lastStockRequest(fake)['body']['quantity'], -1);
  });

  testWidgets('Restock starts at 1 rather than the current stock', (tester) async {
    final fake = await pump(tester, menu: [_variantItem(s: 10, m: 40)]);

    await tester.tap(find.text('Stock'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Update Stock'));
    await tester.pumpAndSettle();

    final req = lastStockRequest(fake);
    expect(req['body']['type'], 'restock');
    expect(req['body']['quantity'], 1);
  });

  testWidgets('a tracked item with no variants can be managed and sets stock on the item itself',
      (tester) async {
    final fake = await pump(tester, menu: [_simpleTrackedItem(stock: 5)]);

    await tester.tap(find.text('Stock'));
    await tester.pumpAndSettle();
    expect(find.text('Currently 5 in stock'), findsOneWidget);
    await tester.tap(find.text('Set Quantity'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.remove_circle_outline_rounded));
    await tester.pump();
    await tester.tap(find.text('Update Stock'));
    await tester.pumpAndSettle();

    final req = lastStockRequest(fake);
    expect(req['path'], '/merchant/menu/2/stock');
    expect(req['body']['variant_id'], isNull);
    expect(req['body']['quantity'], -1);
  });

  testWidgets('one sold-out combination does not mark the whole item sold out', (tester) async {
    await pump(tester, menu: [_variantItem(s: 0, m: 40)]);
    expect(find.text('Sold out'), findsNothing);
  });

  testWidgets('an item is sold out once every combination is', (tester) async {
    await pump(tester, menu: [_variantItem(s: 0, m: 0)]);
    expect(find.text('Sold out'), findsOneWidget);
  });

  testWidgets('archived items can be listed and restored', (tester) async {
    final archivedItem = {
      ..._simpleTrackedItem(stock: 5),
      'id': 9,
      'name': 'Old Lamp',
    };
    final fake = await pump(tester, menu: [_simpleTrackedItem(stock: 5)], archived: [archivedItem]);

    await tester.tap(find.text('Archived'));
    await tester.pumpAndSettle();

    expect(fake.requests.any((r) => r['method'] == 'GET' && r['query'] == 'filter=archived'), isTrue);
    expect(find.text('Old Lamp'), findsOneWidget);
    expect(find.text('Candle'), findsNothing);
    expect(find.byType(Switch), findsNothing);

    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();

    final restore = fake.requests.lastWhere((r) => r['method'] == 'POST');
    expect(restore['path'], '/merchant/menu/9/restore');
    expect(find.text('Old Lamp'), findsNothing);
  });

  testWidgets('tapping "Needs attention" lists the reasons', (tester) async {
    final flagged = {
      ..._simpleTrackedItem(stock: 5),
      'needs_attention': true,
      'needs_attention_reasons': ['Prep time is required', 'NAFDAC Reg. No. is required'],
    };
    await pump(tester, menu: [flagged]);

    await tester.tap(find.text('Needs attention'));
    await tester.pumpAndSettle();

    expect(find.text('• Prep time is required'), findsOneWidget);
    expect(find.text('• NAFDAC Reg. No. is required'), findsOneWidget);
  });
  group('OptionGroupsEditor option photos', () {
    MenuItemOptionGroup colourGroup() => MenuItemOptionGroup(
          id: 7,
          name: 'Colour',
          displayType: 'swatch',
          minSelect: 1,
          maxSelect: 1,
          options: [
            MenuItemOption(id: 51, name: 'Navy', swatchHex: '#1F2A44'),
            MenuItemOption(id: 52, name: 'Black', swatchHex: '#111111'),
          ],
        );

    File tinyImage() {
      final dir = Directory.systemTemp.createTempSync('opt_photo');
      addTearDown(() => dir.deleteSync(recursive: true));
      return File('${dir.path}/navy.jpg')..writeAsBytesSync(List.filled(64, 1));
    }

    testWidgets('picking a photo reports it against that option', (tester) async {
      setLargeViewport(tester);
      final file = tinyImage();
      Map<int, File>? reported;

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: OptionGroupsEditor(
              initialGroups: [colourGroup()],
              onGroupsChanged: (_) {},
              imagePicker: () async => file,
              onPendingImagesChanged: (m) => reported = m,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('option-photo-52')));
      await tester.pumpAndSettle();

      expect(reported?.keys.toList(), [52]);
      expect(reported![52]!.path, file.path);
    });

    testWidgets('a pending photo is forgotten when its option is removed', (tester) async {
      setLargeViewport(tester);
      final file = tinyImage();
      Map<int, File>? reported;

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: OptionGroupsEditor(
              initialGroups: [colourGroup()],
              initialPendingImages: {51: file},
              onGroupsChanged: (_) {},
              onPendingImagesChanged: (m) => reported = m,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      // Remove the first option (the close button on its row).
      await tester.tap(find.byIcon(Icons.close_rounded).first);
      await tester.pumpAndSettle();

      expect(reported, isNotNull);
      expect(reported!.containsKey(51), isFalse);
    });
  });
  group('VariantStockGrid with stock tracking off', () {
    Future<void> pumpGrid(WidgetTester tester, {required bool trackStock}) async {
      setLargeViewport(tester);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: VariantStockGrid(
              axisGroups: [
                MenuItemOptionGroup(
                  id: 1,
                  name: 'Size',
                  minSelect: 1,
                  maxSelect: 1,
                  isVariantAxis: true,
                  options: [
                    MenuItemOption(id: 11, name: 'S'),
                    MenuItemOption(id: 12, name: 'M'),
                  ],
                ),
              ],
              existingVariants: const [],
              basePrice: 5000,
              trackStock: trackStock,
              onVariantsChanged: (_, __) {},
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('stock fields are inactive and bulk stock is hidden', (tester) async {
      await pumpGrid(tester, trackStock: false);

      expect(find.text('Bulk Stock'), findsNothing);
      expect(find.text('Off'), findsNWidgets(2));
      final stockFields = tester.widgetList<TextField>(
        find.widgetWithText(TextField, 'Off'),
      );
      expect(stockFields.every((f) => f.enabled == false), isTrue);
    });

    testWidgets('stock fields work as before when tracking is on', (tester) async {
      await pumpGrid(tester, trackStock: true);

      expect(find.text('Bulk Stock'), findsOneWidget);
      expect(find.text('Off'), findsNothing);
    });
  });
}
