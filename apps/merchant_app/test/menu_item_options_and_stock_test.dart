import 'dart:convert';
import 'package:core/api_client.dart';
import 'package:core/models/item_schema.dart';
import 'package:core/models/menu_item_option.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:merchant_app/screens/bulk_add_menu_items_screen.dart';
import 'package:merchant_app/screens/menu_manager_screen.dart';
import 'package:merchant_app/widgets/option_groups_editor.dart';
import 'package:merchant_app/widgets/variant_stock_grid.dart';

class _MockHttpClient extends http.BaseClient {
  final List<Map<String, dynamic>> recordedRequests = [];
  final Map<String, dynamic> customResponses = {};

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = request is http.Request ? request.body : '';
    final urlPath = request.url.path;

    recordedRequests.add({
      'method': request.method,
      'url': request.url.toString(),
      'path': urlPath,
      'body': body.isNotEmpty ? jsonDecode(body) : null,
    });

    if (customResponses.containsKey(urlPath)) {
      final res = customResponses[urlPath]!;
      return http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode(res))),
        200,
        headers: {'content-type': 'application/json'},
      );
    }

    return http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode({'success': true}))),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
}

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

  final testSchema = ItemSchema(
    version: 1,
    optionsEnabled: true,
    variantStock: 'required',
    requireItemImage: true,
    requirePrepTime: false,
    prescriptionFlag: false,
    limits: const {
      'max_groups': 10,
      'max_values_per_group': 30,
      'max_axes': 3,
      'max_variants': 100,
    },
    attributes: [
      SchemaAttribute(
        key: 'brand',
        label: 'Brand',
        type: 'text',
        required: true,
      ),
      SchemaAttribute(
        key: 'material',
        label: 'Material',
        type: 'select',
        choices: ['Cotton', 'Polyester', 'Denim'],
        required: false,
      ),
    ],
    optionTemplates: [
      SchemaOptionTemplate(
        key: 'size',
        name: 'Size',
        displayType: 'chips',
        minSelect: 1,
        maxSelect: 1,
        isVariantAxis: true,
        requirement: 'required',
        locked: true,
        allowCustomValues: false,
        values: [
          SchemaOptionTemplateValue(name: 'S'),
          SchemaOptionTemplateValue(name: 'M'),
          SchemaOptionTemplateValue(name: 'L'),
        ],
      ),
      SchemaOptionTemplate(
        key: 'colour',
        name: 'Colour',
        displayType: 'swatch',
        minSelect: 1,
        maxSelect: 1,
        isVariantAxis: true,
        requirement: 'required',
        locked: false,
        allowCustomValues: true,
        values: [
          SchemaOptionTemplateValue(name: 'Navy', swatchHex: '#1F2A44'),
          SchemaOptionTemplateValue(name: 'Black', swatchHex: '#000000'),
        ],
      ),
    ],
  );

  group('OptionGroupsEditor widget tests', () {
    testWidgets('renders templates and respects locked group constraints', (tester) async {
      setLargeViewport(tester);

      final initialGroups = [
        MenuItemOptionGroup(
          id: 1,
          templateKey: 'size',
          name: 'Size',
          displayType: 'chips',
          minSelect: 1,
          maxSelect: 1,
          isVariantAxis: true,
          options: [
            MenuItemOption(id: 10, name: 'S', isAvailable: true),
            MenuItemOption(id: 11, name: 'M', isAvailable: true),
          ],
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OptionGroupsEditor(
              schema: testSchema,
              initialGroups: initialGroups,
              onGroupsChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Size'), findsWidgets);
      // Group name is locked as Text, not an editable TextFormField
      // Only the 2 options have TextFormFields (name and price each); the group name is locked text
      expect(find.byType(TextFormField), findsNWidgets(4));
      // Locked group has no delete icon button
      expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
      // allowCustomValues is false, so no Add Option button
      expect(find.text('Add Size'), findsNothing);
    });

    testWidgets('editing an item does not add template groups it never had', (tester) async {
      setLargeViewport(tester);
      List<MenuItemOptionGroup>? notified;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OptionGroupsEditor(
              schema: testSchema,
              initialGroups: const [],
              prefillTemplates: false,
              onGroupsChanged: (g) => notified = g,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(notified, isNull);
      expect(find.text('Size'), findsNothing);
    });

    testWidgets('variant prices include each option price delta, as the server charges them', (tester) async {
      setLargeViewport(tester);

      final axisGroups = [
        MenuItemOptionGroup(
          id: 1,
          name: 'Size',
          isVariantAxis: true,
          options: [
            MenuItemOption(id: 10, name: 'S', isAvailable: true),
            MenuItemOption(id: 11, name: 'L', priceDelta: 500, isAvailable: true),
          ],
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: VariantStockGrid(
                axisGroups: axisGroups,
                existingVariants: const [],
                basePrice: 2500.0,
                schema: testSchema,
                onVariantsChanged: (_, __) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final prices = tester.widgetList<EditableText>(find.byType(EditableText)).map((e) => e.controller.text);
      expect(prices, containsAll(['2500', '3000']));
    });

    testWidgets('an axis already on an item stays visible and can be turned off in a category without variants', (tester) async {
      setLargeViewport(tester);
      List<MenuItemOptionGroup>? notified;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OptionGroupsEditor(
              schema: ItemSchema(variantStock: 'off'),
              initialGroups: [
                MenuItemOptionGroup(
                  id: 1,
                  name: 'Size',
                  minSelect: 1,
                  maxSelect: 1,
                  isVariantAxis: true,
                  options: [MenuItemOption(id: 10, name: 'S', isAvailable: true)],
                ),
              ],
              onGroupsChanged: (g) => notified = g,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Not available for this category. Turn off to save.'), findsOneWidget);

      // Turning it off clears the required flag, and the option is kept.
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(notified!.single.isVariantAxis, false);
      expect(notified!.single.minSelect, 0);
    });

    testWidgets('allows adding custom values when allowCustomValues is true', (tester) async {
      setLargeViewport(tester);

      final initialGroups = [
        MenuItemOptionGroup(
          id: 2,
          templateKey: 'colour',
          name: 'Colour',
          displayType: 'swatch',
          minSelect: 1,
          maxSelect: 1,
          isVariantAxis: true,
          options: [
            MenuItemOption(id: 20, name: 'Navy', swatchHex: '#1F2A44', isAvailable: true),
          ],
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OptionGroupsEditor(
              schema: testSchema,
              initialGroups: initialGroups,
              onGroupsChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Add Colour'), findsOneWidget);
      await tester.tap(find.text('Add Colour'));
      await tester.pumpAndSettle();

      expect(find.byType(TextFormField), findsNWidgets(5)); // Group name + 2 options, each with name and price
    });

    testWidgets('new groups and options get distinct, non-zero temporary IDs', (tester) async {
      // C4 regression: a shared `0` sentinel for every unsaved group/option meant two
      // different brand-new combinations (e.g. S/Navy and M/Black on a fresh item) both
      // resolved to sorted option_ids "0,0" in the stock grid, silently colliding and making
      // per-combination stock impossible to enter correctly before the first save.
      setLargeViewport(tester);

      List<MenuItemOptionGroup>? latestGroups;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OptionGroupsEditor(
              schema: null,
              initialGroups: const [],
              onGroupsChanged: (groups) => latestGroups = groups,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Add a brand-new group (id must not be 0, and must differ across groups).
      await tester.tap(find.text('Add Group'));
      await tester.pumpAndSettle();

      expect(latestGroups, isNotNull);
      expect(latestGroups!.length, 1);
      final group = latestGroups!.first;
      expect(group.id, isNot(0));

      // Add two options to that same group; both used to be id 0.
      final addOptionButton = find.text('Add ${group.name}');
      await tester.tap(addOptionButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add ${latestGroups!.first.name}'));
      await tester.pumpAndSettle();

      final options = latestGroups!.first.options;
      expect(options.length, 2);
      expect(options[0].id, isNot(0));
      expect(options[1].id, isNot(0));
      expect(options[0].id, isNot(equals(options[1].id)));
      expect(options[0].id, isNot(equals(group.id)));
    });
  });

  group('VariantStockGrid widget tests', () {
    testWidgets('calculates cartesian product combinations and bulk stock setting', (tester) async {
      setLargeViewport(tester);

      final axisGroups = [
        MenuItemOptionGroup(
          id: 1,
          name: 'Size',
          isVariantAxis: true,
          options: [
            MenuItemOption(id: 10, name: 'S', isAvailable: true),
            MenuItemOption(id: 11, name: 'M', isAvailable: true),
          ],
        ),
        MenuItemOptionGroup(
          id: 2,
          name: 'Colour',
          isVariantAxis: true,
          options: [
            MenuItemOption(id: 20, name: 'Navy', isAvailable: true),
            MenuItemOption(id: 21, name: 'Black', isAvailable: true),
          ],
        ),
      ];

      List<MenuItemVariant> savedVariants = [];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: VariantStockGrid(
                axisGroups: axisGroups,
                existingVariants: const [],
                basePrice: 8000.0,
                schema: testSchema,
                onVariantsChanged: (v, hasErrors) => savedVariants = v,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 2 sizes * 2 colours = 4 combinations
      expect(find.textContaining('4 combinations'), findsOneWidget);
      expect(find.text('S / Navy'), findsOneWidget);
      expect(find.text('S / Black'), findsOneWidget);
      expect(find.text('M / Navy'), findsOneWidget);
      expect(find.text('M / Black'), findsOneWidget);

      // Tap "Bulk Stock" button
      await tester.tap(find.text('Bulk Stock'));
      await tester.pumpAndSettle();

      expect(find.text('Set All Stock Quantities'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'e.g. 10'), '15');
      await tester.tap(find.text('Apply to All'));
      await tester.pumpAndSettle();

      // All 4 variants should have stock 15
      expect(savedVariants.length, 4);
      for (final v in savedVariants) {
        expect(v.stockQuantity, 15);
      }
    });

    testWidgets('warns when combination limit exceeds 100', (tester) async {
      setLargeViewport(tester);

      // Create groups with 11 x 10 = 110 combinations
      final axisGroups = [
        MenuItemOptionGroup(
          id: 1,
          name: 'Size',
          isVariantAxis: true,
          options: List.generate(11, (i) => MenuItemOption(id: 100 + i, name: 'S$i', isAvailable: true)),
        ),
        MenuItemOptionGroup(
          id: 2,
          name: 'Colour',
          isVariantAxis: true,
          options: List.generate(10, (i) => MenuItemOption(id: 200 + i, name: 'C$i', isAvailable: true)),
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: VariantStockGrid(
                axisGroups: axisGroups,
                existingVariants: const [],
                basePrice: 5000.0,
                schema: testSchema,
                onVariantsChanged: (_, __) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Too many combinations (110/100)'), findsOneWidget);
    });
  });

  group('MenuManagerScreen widget tests', () {
    testWidgets('displays items, filters by category, and toggles availability', (tester) async {
      setLargeViewport(tester);

      final mockHttp = _MockHttpClient();
      mockHttp.customResponses['/merchant/menu'] = {
        'menu': [
          {
            'id': 1,
            'merchant_id': 10,
            'name': 'Classic Tee',
            'price': 8000.0,
            'category': 'Apparel',
            'is_available': true,
            'has_options': true,
            'track_stock': true,
            'low_stock': true,
            'stock_left': 2,
            'needs_attention': false,
            'option_groups': [
              {
                'id': 101,
                'name': 'Size',
                'min_select': 1,
                'max_select': 1,
                'is_variant_axis': true,
                'options': [
                  {'id': 1001, 'name': 'S', 'price_delta': 0.0, 'is_available': true}
                ]
              }
            ],
            'variants': [
              {
                'id': 501,
                'option_ids': [1001],
                'price': 8000.0,
                'stock_quantity': 2,
                'is_available': true,
                'low_stock': true,
                'stock_left': 2,
              }
            ]
          },
          {
            'id': 2,
            'merchant_id': 10,
            'name': 'Vintage Hoodie',
            'price': 15000.0,
            'category': 'Apparel',
            'is_available': false,
            'has_options': false,
            'track_stock': false,
            'low_stock': false,
            'needs_attention': true,
            'option_groups': [],
            'variants': []
          },
          {
            'id': 3,
            'merchant_id': 10,
            'name': 'Apple Juice',
            'price': 1200.0,
            'category': 'Beverages',
            'is_available': true,
            'has_options': false,
            'track_stock': false,
            'low_stock': false,
            'needs_attention': false,
            'option_groups': [],
            'variants': []
          },
        ]
      };

      final apiClient = ApiClient(
        baseUrl: 'https://example.test',
        authToken: 'test-token',
        client: mockHttp,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: MenuManagerScreen(apiClient: apiClient),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle();

      // Verify category headers
      expect(find.text('APPAREL'), findsOneWidget);
      expect(find.text('BEVERAGES'), findsOneWidget);

      // Verify items
      expect(find.text('Classic Tee'), findsOneWidget);
      expect(find.text('Vintage Hoodie'), findsOneWidget);
      expect(find.text('Apple Juice'), findsOneWidget);

      // Verify chips
      expect(find.text('Needs attention'), findsOneWidget);
      expect(find.text('1 option'), findsOneWidget);
      expect(find.text('Low stock (2 left)'), findsOneWidget);

      // Filter by "Needs Attention"
      await tester.tap(find.textContaining('Needs Attention'));
      await tester.pumpAndSettle();

      expect(find.text('Vintage Hoodie'), findsOneWidget);
      expect(find.text('Classic Tee'), findsNothing);
      expect(find.text('Apple Juice'), findsNothing);

      // Filter by "Low Stock"
      await tester.tap(find.textContaining('Low Stock'));
      await tester.pumpAndSettle();

      expect(find.text('Classic Tee'), findsOneWidget);
      expect(find.text('Vintage Hoodie'), findsNothing);
      expect(find.text('Apple Juice'), findsNothing);

      // Switch back to "All"
      await tester.tap(find.textContaining('All (3)'));
      await tester.pumpAndSettle();

      // Test optimistic availability toggle on Classic Tee
      final switches = find.byType(Switch);
      expect(switches, findsNWidgets(3));
      await tester.tap(switches.first);
      await tester.pump();

      // Check API request was sent
      final toggleReq = mockHttp.recordedRequests.firstWhere(
        (r) => r['path'] == '/merchant/menu/1/toggle',
      );
      expect(toggleReq['body'], {'is_available': false});

      // Test Stock Quick Sheet
      final stockButton = find.widgetWithText(TextButton, 'Stock');
      expect(stockButton, findsOneWidget);
      await tester.tap(stockButton);
      await tester.pumpAndSettle();

      expect(find.text('Manage Stock: Classic Tee'), findsOneWidget);
      expect(find.text('Restock (+)'), findsOneWidget);
      expect(find.text('Update Stock'), findsOneWidget);
    });
  });
}
