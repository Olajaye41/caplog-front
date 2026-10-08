import 'dart:convert';

import 'package:core/api_client.dart';
import 'package:core/auth_repository.dart';
import 'package:core/auth_store.dart';
import 'package:core/models/item_schema.dart';
import 'package:core/models/menu_item.dart';
import 'package:core/models/menu_item_option.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';
import 'package:merchant_app/providers/item_schema_provider.dart';
import 'package:merchant_app/screens/menu_item_form_screen.dart';

// ── Test doubles ─────────────────────────────────────────────────────────────

class _TestAuthStore extends AuthStore {
  _TestAuthStore() : super(AuthRepository.instance);

  @override
  String? get token => 'test-token';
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

    Map<String, dynamic> reply;
    if (request.url.path.endsWith('/option-groups')) {
      final sentGroups = (body['groups'] as List?) ?? [];
      reply = {
        'item': {
          'id': 7,
          'option_groups': sentGroups.asMap().entries.map((e) {
            final opts = ((e.value as Map)['options'] as List?) ?? [];
            return {
              'sort_order': e.key,
              'options': opts.asMap().entries
                  .map((oe) => {'id': 100 + oe.key, 'sort_order': oe.key})
                  .toList(),
            };
          }).toList(),
        },
      };
    } else {
      reply = {'item': {'id': 7}};
    }

    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(reply))),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}

class _Req {
  final String method, path;
  final Map<String, dynamic> body;
  const _Req(this.method, this.path, this.body);
}

// ── Helpers ───────────────────────────────────────────────────────────────────

MenuItem _item({
  int id = 1,
  String name = 'Jollof Rice',
  double price = 2500,
  String category = 'Meals',
  String? description,
  bool requiresPrep = false,
  int prepTimeMinutes = 0,
  bool trackStock = false,
  int? stockQuantity,
  bool? requiresAcceptance,
  List<MenuItemOptionGroup> optionGroups = const [],
  List<MenuItemVariant> variants = const [],
}) {
  return MenuItem(
    id: id,
    merchantId: 1,
    name: name,
    price: price,
    category: category,
    description: description,
    isAvailable: true,
    requiresPrep: requiresPrep,
    prepTimeMinutes: prepTimeMinutes,
    trackStock: trackStock,
    stockQuantity: stockQuantity,
    metadata: requiresAcceptance == null ? null : {'requires_acceptance': requiresAcceptance},
    optionGroups: optionGroups,
    variants: variants,
  );
}

/// Wraps the screen in a MaterialApp with an AuthStore so it renders.
/// The screen is pushed as a route so ModalRoute.of(context)?.settings.arguments
/// can carry an optional existing item.
Widget _buildApp({MenuItem? item, ApiClient? apiClient, ItemSchemaProvider? schemaProvider}) {
  final providers = <SingleChildWidget>[
    ChangeNotifierProvider<AuthStore>.value(value: _TestAuthStore()),
    if (schemaProvider != null)
      ChangeNotifierProvider<ItemSchemaProvider>.value(value: schemaProvider),
  ];
  return MultiProvider(
    providers: providers,
    child: MaterialApp(
      home: Builder(builder: (context) {
        return ElevatedButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => MultiProvider(
                providers: providers,
                child: MenuItemFormScreen(apiClient: apiClient),
              ),
              settings: RouteSettings(arguments: item),
            ),
          ),
          child: const Text('Open'),
        );
      }),
    ),
  );
}

Future<void> _openForm(WidgetTester tester, {MenuItem? item, ApiClient? apiClient, ItemSchemaProvider? schemaProvider}) async {
  await tester.pumpWidget(_buildApp(item: item, apiClient: apiClient, schemaProvider: schemaProvider));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

// ── Tests ─────────────────────────────────────────────────────────────────────

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('new item', () {
    testWidgets('renders Add Item title and core form fields', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await _openForm(tester);

      expect(find.text('Add Item'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Item Name'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Description'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Price'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Category'), findsOneWidget);
      expect(find.text('Save Changes'), findsOneWidget);
    });

    testWidgets('requires prep toggle reveals prep minute chips', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await _openForm(tester);

      expect(find.text('15m'), findsNothing);

      await tester.tap(find.widgetWithText(SwitchListTile, 'Requires Prep Time'));
      await tester.pumpAndSettle();

      expect(find.text('15m'), findsOneWidget);
    });

    testWidgets('validation: name, price, and category are required', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await _openForm(tester);

      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();

      expect(find.text('Required'), findsNWidgets(3));
    });

    testWidgets('validation: prep minutes set to 0 triggers Invalid error', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await _openForm(tester);

      await tester.enterText(find.widgetWithText(TextFormField, 'Item Name'), 'Burger');
      await tester.enterText(find.widgetWithText(TextFormField, 'Price'), '2000');
      await tester.enterText(find.widgetWithText(TextFormField, 'Category'), 'Meals');
      await tester.tap(find.widgetWithText(SwitchListTile, 'Requires Prep Time'));
      await tester.pumpAndSettle();

      // Clear to 0 — invalid prep time.
      final prepField = find.descendant(
        of: find.byType(Form),
        matching: find.byType(TextFormField),
      ).last;
      await tester.enterText(prepField, '0');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();

      expect(find.text('Invalid'), findsOneWidget);
    });

    testWidgets('saves a plain new item with one POST request', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final mockHttp = _RecordingHttpClient();
      final api = ApiClient(baseUrl: 'https://example.test', authToken: 'tok', client: mockHttp);

      await _openForm(tester, apiClient: api);

      await tester.enterText(find.widgetWithText(TextFormField, 'Item Name'), 'Jollof Rice');
      await tester.enterText(find.widgetWithText(TextFormField, 'Price'), '2500');
      await tester.enterText(find.widgetWithText(TextFormField, 'Category'), 'Meals');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();

      expect(mockHttp.requests, hasLength(1));
      expect(mockHttp.requests.single.method, 'POST');
      expect(mockHttp.requests.single.path, '/merchant/menu');
      expect(mockHttp.requests.single.body['name'], 'Jollof Rice');
      expect(mockHttp.requests.single.body['price'], '2500');
      expect(mockHttp.requests.single.body['category'], 'Meals');
    });

    testWidgets('toggling acceptance on sends requires_acceptance=1', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final mockHttp = _RecordingHttpClient();
      final api = ApiClient(baseUrl: 'https://example.test', authToken: 'tok', client: mockHttp);

      await _openForm(tester, apiClient: api);

      await tester.enterText(find.widgetWithText(TextFormField, 'Item Name'), 'Suya');
      await tester.enterText(find.widgetWithText(TextFormField, 'Price'), '1000');
      await tester.enterText(find.widgetWithText(TextFormField, 'Category'), 'Grills');
      await tester.tap(find.widgetWithText(SwitchListTile, 'Require order acceptance'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();

      expect(mockHttp.requests.single.body['requires_acceptance'], '1');
    });

    testWidgets('not touching acceptance omits the field from the payload', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final mockHttp = _RecordingHttpClient();
      final api = ApiClient(baseUrl: 'https://example.test', authToken: 'tok', client: mockHttp);

      await _openForm(tester, apiClient: api);

      await tester.enterText(find.widgetWithText(TextFormField, 'Item Name'), 'Water');
      await tester.enterText(find.widgetWithText(TextFormField, 'Price'), '300');
      await tester.enterText(find.widgetWithText(TextFormField, 'Category'), 'Drinks');
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();

      expect(mockHttp.requests.single.body.containsKey('requires_acceptance'), isFalse);
    });
  });

  group('edit existing item', () {
    testWidgets('pre-fills all fields from the existing item', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final item = _item(
        name: 'Fried Chicken',
        price: 3500,
        category: 'Mains',
        description: 'Crispy thighs',
        requiresPrep: true,
        prepTimeMinutes: 20,
      );

      await _openForm(tester, item: item);

      expect(find.text('Edit Item'), findsOneWidget);

      final nameCtrl = tester
          .widget<TextFormField>(find.widgetWithText(TextFormField, 'Item Name'))
          .controller;
      expect(nameCtrl?.text, 'Fried Chicken');

      final priceCtrl = tester
          .widget<TextFormField>(find.widgetWithText(TextFormField, 'Price'))
          .controller;
      expect(priceCtrl?.text, '3500');

      final catCtrl = tester
          .widget<TextFormField>(find.widgetWithText(TextFormField, 'Category'))
          .controller;
      expect(catCtrl?.text, 'Mains');
    });

    testWidgets('save sends PUT method via _method field', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final mockHttp = _RecordingHttpClient();
      final api = ApiClient(baseUrl: 'https://example.test', authToken: 'tok', client: mockHttp);
      final item = _item(id: 42, name: 'Plantain', price: 800, category: 'Sides');

      await _openForm(tester, item: item, apiClient: api);
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();

      final postReq = mockHttp.requests.first;
      expect(postReq.path, '/merchant/menu/42');
      expect(postReq.body['_method'], 'PUT');
      expect(postReq.body['name'], 'Plantain');
    });

    testWidgets('toggling acceptance off sends empty string to clear the override', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final mockHttp = _RecordingHttpClient();
      final api = ApiClient(baseUrl: 'https://example.test', authToken: 'tok', client: mockHttp);
      final item = _item(id: 5, name: 'Shawarma', price: 2000, category: 'Wraps',
          requiresAcceptance: true);

      await _openForm(tester, item: item, apiClient: api);
      await tester.tap(find.widgetWithText(SwitchListTile, 'Require order acceptance'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();

      expect(mockHttp.requests.first.body['requires_acceptance'], '');
    });

    testWidgets('acceptance unchanged does not appear in the payload', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final mockHttp = _RecordingHttpClient();
      final api = ApiClient(baseUrl: 'https://example.test', authToken: 'tok', client: mockHttp);
      final item = _item(id: 3, name: 'Chin Chin', price: 500, category: 'Snacks',
          requiresAcceptance: true);

      await _openForm(tester, item: item, apiClient: api);
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();

      expect(mockHttp.requests.first.body.containsKey('requires_acceptance'), isFalse);
    });

    testWidgets('editing item with option groups calls the option-groups endpoint', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final mockHttp = _RecordingHttpClient();
      final api = ApiClient(baseUrl: 'https://example.test', authToken: 'tok', client: mockHttp);
      final item = _item(
        id: 9,
        name: 'Burger',
        price: 3500,
        category: 'Fast Food',
        optionGroups: [
          MenuItemOptionGroup(
            id: 1,
            name: 'Sauce',
            minSelect: 0,
            maxSelect: 1,
            options: [
              MenuItemOption(id: 10, name: 'Ketchup'),
              MenuItemOption(id: 11, name: 'Mayo', priceDelta: 100),
            ],
          ),
        ],
      );

      await _openForm(tester, item: item, apiClient: api);
      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();

      final paths = mockHttp.requests.map((r) => '${r.method} ${r.path}').toList();
      expect(paths, contains('PUT /merchant/menu/9/option-groups'));

      final groupsReq = mockHttp.requests.firstWhere((r) => r.path.endsWith('/option-groups'));
      final groups = groupsReq.body['groups'] as List;
      expect(groups, hasLength(1));
      expect((groups.first as Map)['name'], 'Sauce');
      final options = (groups.first as Map)['options'] as List;
      expect(options, hasLength(2));
      expect((options[1] as Map)['price_delta'], 100.0);
    });
  });

  group('stock tracking', () {
    testWidgets('track stock toggle shows stock quantity field when no variant axes', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await _openForm(tester);

      expect(find.widgetWithText(TextFormField, 'Stock quantity'), findsNothing);

      await tester.tap(find.widgetWithText(SwitchListTile, 'Track stock'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextFormField, 'Stock quantity'), findsOneWidget);
    });

    testWidgets('saving with track_stock on and blank quantity shows snack bar, no request', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final mockHttp = _RecordingHttpClient();
      final api = ApiClient(baseUrl: 'https://example.test', authToken: 'tok', client: mockHttp);

      await _openForm(tester, apiClient: api);

      await tester.enterText(find.widgetWithText(TextFormField, 'Item Name'), 'Eba');
      await tester.enterText(find.widgetWithText(TextFormField, 'Price'), '1500');
      await tester.enterText(find.widgetWithText(TextFormField, 'Category'), 'Swallows');
      await tester.tap(find.widgetWithText(SwitchListTile, 'Track stock'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();

      expect(find.text('Enter the stock quantity for this item.'), findsOneWidget);
      expect(mockHttp.requests, isEmpty);
    });

    testWidgets('saving with stock quantity sends track_stock and quantity to variants endpoint',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final mockHttp = _RecordingHttpClient();
      final api = ApiClient(baseUrl: 'https://example.test', authToken: 'tok', client: mockHttp);

      await _openForm(tester, apiClient: api);

      await tester.enterText(find.widgetWithText(TextFormField, 'Item Name'), 'Eba');
      await tester.enterText(find.widgetWithText(TextFormField, 'Price'), '1500');
      await tester.enterText(find.widgetWithText(TextFormField, 'Category'), 'Swallows');
      await tester.tap(find.widgetWithText(SwitchListTile, 'Track stock'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Stock quantity'), '20');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();

      final varReq = mockHttp.requests.firstWhere((r) => r.path.endsWith('/variants'));
      expect(varReq.body['track_stock'], isTrue);
      expect(varReq.body['stock_quantity'], 20);
    });
  });

  group('schema attributes', () {
    ItemSchemaProvider _schemaWithNafdac() {
      final provider = ItemSchemaProvider();
      provider.setSchemaForTesting(ItemSchema(
        variantStock: 'off',
        attributes: [
          SchemaAttribute(key: 'nafdac_reg_no', label: 'NAFDAC Reg No', type: 'text', required: true),
        ],
      ));
      return provider;
    }

    testWidgets('required attribute field appears when schema is loaded', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await _openForm(tester, schemaProvider: _schemaWithNafdac());

      expect(find.widgetWithText(TextFormField, 'NAFDAC Reg No'), findsOneWidget);
    });

    testWidgets('attribute value is sent as metadata[attributes][key]', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final mockHttp = _RecordingHttpClient();
      final api = ApiClient(baseUrl: 'https://example.test', authToken: 'tok', client: mockHttp);

      await _openForm(tester, apiClient: api, schemaProvider: _schemaWithNafdac());

      await tester.enterText(find.widgetWithText(TextFormField, 'Item Name'), 'Panadol');
      await tester.enterText(find.widgetWithText(TextFormField, 'Price'), '500');
      await tester.enterText(find.widgetWithText(TextFormField, 'Category'), 'Medicine');
      await tester.enterText(find.widgetWithText(TextFormField, 'NAFDAC Reg No'), 'A4-0218L');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();

      expect(mockHttp.requests, hasLength(1));
      // Must use the metadata[attributes][key] format the backend expects.
      expect(mockHttp.requests.single.body['metadata[attributes][nafdac_reg_no]'], 'A4-0218L');
    });

    testWidgets('leaving required attribute empty blocks save and shows snackbar', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final mockHttp = _RecordingHttpClient();
      final api = ApiClient(baseUrl: 'https://example.test', authToken: 'tok', client: mockHttp);

      await _openForm(tester, apiClient: api, schemaProvider: _schemaWithNafdac());

      await tester.enterText(find.widgetWithText(TextFormField, 'Item Name'), 'Panadol');
      await tester.enterText(find.widgetWithText(TextFormField, 'Price'), '500');
      await tester.enterText(find.widgetWithText(TextFormField, 'Category'), 'Medicine');
      // Intentionally leave NAFDAC blank.
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();

      // Inline validator AND snackbar both fire — check at least one is shown.
      expect(find.text('NAFDAC Reg No is required'), findsAtLeastNWidgets(1));
      expect(mockHttp.requests, isEmpty);
    });
  });

  group('prescription and delete', () {
    testWidgets('prescription switch is sent only for prescription categories', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final provider = ItemSchemaProvider();
      provider.setSchemaForTesting(ItemSchema(prescriptionFlag: true, variantStock: 'off'));
      final mockHttp = _RecordingHttpClient();
      final api = ApiClient(baseUrl: 'https://example.test', authToken: 'tok', client: mockHttp);

      await _openForm(tester, apiClient: api, schemaProvider: provider);
      expect(find.text('Requires prescription'), findsOneWidget);

      await tester.tap(find.text('Requires prescription'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Item Name'), 'Amoxil');
      await tester.enterText(find.widgetWithText(TextFormField, 'Price'), '1200');
      await tester.enterText(find.widgetWithText(TextFormField, 'Category'), 'Drugs');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save Changes'));
      await tester.pumpAndSettle();

      expect(mockHttp.requests.single.body['metadata[requires_prescription]'], '1');
    });

    testWidgets('prescription switch is hidden for other categories', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await _openForm(tester);

      expect(find.text('Requires prescription'), findsNothing);
    });

    testWidgets('deleting an existing item asks first, then archives it', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final mockHttp = _RecordingHttpClient();
      final api = ApiClient(baseUrl: 'https://example.test', authToken: 'tok', client: mockHttp);

      await _openForm(tester, item: _item(), apiClient: api);
      await tester.ensureVisible(find.text('Delete item'));
      await tester.tap(find.text('Delete item'));
      await tester.pumpAndSettle();

      expect(find.text('Delete this item?'), findsOneWidget);
      expect(mockHttp.requests, isEmpty);

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();

      expect(mockHttp.requests.single.method, 'DELETE');
      expect(mockHttp.requests.single.path, '/merchant/menu/1');
    });

    testWidgets('a new item has no delete action', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await _openForm(tester);

      expect(find.text('Delete item'), findsNothing);
    });
  });
}
