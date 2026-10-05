import 'package:core/models/item_schema.dart';
import 'package:core/models/menu_item_option.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:merchant_app/widgets/option_groups_editor.dart';
import 'package:merchant_app/widgets/variant_stock_grid.dart';

/// Wires the editor and grid together exactly like MenuItemFormScreen does: the parent keeps the
/// groups/variants in state, rebuilds the axis list on every build, and calls setState from both
/// callbacks.
class _FormHarness extends StatefulWidget {
  final ItemSchema? schema;

  const _FormHarness({this.schema});

  @override
  State<_FormHarness> createState() => _FormHarnessState();
}

class _FormHarnessState extends State<_FormHarness> {
  List<MenuItemOptionGroup> groups = [];
  List<MenuItemVariant> variants = [];
  int gridCallbacks = 0;

  List<MenuItemOptionGroup> get _axisGroups => groups.where((g) => g.isVariantAxis).toList();

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Column(
        children: [
          OptionGroupsEditor(
            initialGroups: groups,
            schema: widget.schema,
            onGroupsChanged: (g) => setState(() => groups = g),
          ),
          if (_axisGroups.isNotEmpty && widget.schema?.variantStock != 'off')
            VariantStockGrid(
              axisGroups: _axisGroups,
              existingVariants: variants,
              basePrice: 1000,
              schema: widget.schema,
              trackStock: true,
              onVariantsChanged: (v, hasErrors) {
                gridCallbacks++;
                setState(() => variants = v);
              },
            ),
        ],
      ),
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

  final groceryLikeSchema = ItemSchema(
    version: 1,
    optionsEnabled: true,
    variantStock: 'optional',
    requireItemImage: false,
    requirePrepTime: false,
    prescriptionFlag: false,
    limits: const {'max_groups': 10, 'max_values_per_group': 30, 'max_axes': 3, 'max_variants': 100},
    attributes: const [],
    optionTemplates: const [],
  );

  Future<void> addGroupAndTurnAxisOn(WidgetTester tester) async {
    await tester.tap(find.text('Add Group'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
  }

  group('variant axis toggle', () {
    testWidgets('turning the axis on for a group with no options does not throw', (tester) async {
      setLargeViewport(tester);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: _FormHarness(schema: groceryLikeSchema)),
      ));
      await tester.pumpAndSettle();

      await addGroupAndTurnAxisOn(tester);

      expect(tester.takeException(), isNull);
      expect(find.textContaining('0 combinations'), findsOneWidget);
    });

    testWidgets('grid does not keep re-notifying the parent while nothing changes', (tester) async {
      setLargeViewport(tester);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: _FormHarness(schema: groceryLikeSchema)),
      ));
      await tester.pumpAndSettle();
      await addGroupAndTurnAxisOn(tester);

      final state = tester.state<_FormHarnessState>(find.byType(_FormHarness));
      final settled = state.gridCallbacks;
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(state.gridCallbacks, settled, reason: 'grid must not notify on every rebuild');
      expect(tester.takeException(), isNull);
    });

    testWidgets('adding options to an axis group grows the combinations', (tester) async {
      setLargeViewport(tester);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: _FormHarness(schema: groceryLikeSchema)),
      ));
      await tester.pumpAndSettle();
      await addGroupAndTurnAxisOn(tester);

      // The per-group "Add <group name>" button adds an option to the group.
      final addOption = find.text('Add New Option Group');
      expect(addOption, findsOneWidget);
      await tester.tap(addOption);
      await tester.pumpAndSettle();

      final state = tester.state<_FormHarnessState>(find.byType(_FormHarness));
      expect(state.groups.first.options.length, 1);
      expect(find.textContaining('1 combinations'), findsOneWidget);

      await tester.tap(find.text('Add New Option Group'));
      await tester.pumpAndSettle();
      expect(state.groups.first.options.length, 2);
      expect(find.textContaining('2 combinations'), findsOneWidget);
      expect(state.variants.length, 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets('turning the axis back off removes the grid and clears the combinations', (tester) async {
      setLargeViewport(tester);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: _FormHarness(schema: groceryLikeSchema)),
      ));
      await tester.pumpAndSettle();
      await addGroupAndTurnAxisOn(tester);

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      expect(find.text('Variant Stock & Combinations'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('editor layout on a narrow phone', () {
    for (final width in [360.0, 393.0]) {
      testWidgets('header and new-group card do not overflow at ${width.toInt()}px wide', (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: _FormHarness(schema: groceryLikeSchema),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'header row');

        await tester.tap(find.text('Add Group'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'new group card');

        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'axis on');
      });
    }
  });
}
