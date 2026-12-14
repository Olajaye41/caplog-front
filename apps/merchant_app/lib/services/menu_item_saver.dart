import 'dart:io';
import 'package:core/api_client.dart';
import 'package:core/models/menu_item_option.dart';
import 'package:http/http.dart' as http;

/// Option groups, variants, stock and option photos for one menu item. These are saved after the
/// item itself, through their own endpoints.
class MenuItemOptions {
  final List<MenuItemOptionGroup> groups;
  final List<MenuItemVariant> variants;
  final bool trackStock;

  /// Item-level stock, used when the item tracks stock and has no variant axes.
  final int? stockQuantity;

  /// Stock as it was loaded. Only figures that differ from these are sent, so a stale copy on the
  /// device cannot overwrite stock that changed while the form was open.
  final int? initialStockQuantity;

  /// Loaded stock per variant id. A variant that is not in this map is new, so its stock is sent.
  final Map<int, int?> initialVariantStock;

  /// Photos chosen for options but not uploaded yet, keyed by option id (negative for options
  /// that don't exist on the server yet).
  final Map<int, File> pendingImages;

  const MenuItemOptions({
    this.groups = const [],
    this.variants = const [],
    this.trackStock = false,
    this.stockQuantity,
    this.initialStockQuantity,
    this.initialVariantStock = const {},
    this.pendingImages = const {},
  });
}

/// The item was created but its option groups, variants or photos failed to save. Retrying with
/// [itemId] as the existing id updates that item instead of creating a duplicate.
class MenuItemSaveIncomplete implements Exception {
  final int itemId;
  final Object cause;

  const MenuItemSaveIncomplete(this.itemId, this.cause);

  @override
  String toString() => cause.toString();
}

class MenuItemSaver {
  final ApiClient api;

  MenuItemSaver(this.api);

  /// Sends the acceptance flag only when it changed. An empty value clears it back to the
  /// merchant's default.
  static void applyAcceptance(
      Map<String, String> fields, bool? current, bool? initial) {
    if (current == initial) return;
    fields['requires_acceptance'] = current == null ? '' : (current ? '1' : '0');
  }

  /// Creates the item, or updates [existingId], then saves its option groups, variants and option
  /// photos. Returns the item id.
  ///
  /// The option endpoints are only called when there is something to save: always when editing,
  /// and on create only when the item has groups, variants or stock tracking, so a plain item
  /// is a single request.
  Future<int> save({
    int? existingId,
    required Map<String, String> fields,
    File? image,
    MenuItemOptions options = const MenuItemOptions(),
  }) async {
    final files = image == null
        ? <http.MultipartFile>[]
        : [await http.MultipartFile.fromPath('image', image.path)];
    final itemPath = existingId == null ? '/merchant/menu' : '/merchant/menu/$existingId';
    final itemFields = {
      ...fields,
      if (existingId != null) '_method': 'PUT',
    };
    final response = await api.postMultipart(itemPath, itemFields, files: files);
    final itemId = existingId ?? ((response['item']['id'] as num).toInt());
    try {
      await _saveOptions(itemId, options, isUpdate: existingId != null);
    } catch (e) {
      if (existingId != null) rethrow;
      throw MenuItemSaveIncomplete(itemId, e);
    }
    return itemId;
  }

  Future<void> _saveOptions(int itemId, MenuItemOptions options, {required bool isUpdate}) async {
    final syncGroups = isUpdate || options.groups.isNotEmpty;
    final syncVariants = isUpdate || options.trackStock || options.variants.isNotEmpty;

    final optionIdMap = <int, int>{};
    if (syncGroups) {
      final response = await api.put(
        '/merchant/menu/$itemId/option-groups',
        {'groups': _groupsPayload(options.groups)},
      );
      final List? savedGroups = (response is Map)
          ? (response['item']?['option_groups'] as List? ??
              response['option_groups'] as List? ??
              response['data']?['option_groups'] as List? ??
              (response['data'] is List ? response['data'] as List : null))
          : null;
      if (savedGroups != null) {
        optionIdMap.addAll(_savedOptionIds(options.groups, savedGroups));
      }
    }

    if (syncVariants) {
      final hasAxes = options.groups.any((g) => g.isVariantAxis);
      await api.put('/merchant/menu/$itemId/variants', {
        'track_stock': options.trackStock,
        if (options.trackStock && !hasAxes && options.stockQuantity != options.initialStockQuantity)
          'stock_quantity': options.stockQuantity,
        'variants': options.variants
            .map((v) => {
                  'option_ids': v.optionIds.map((id) => optionIdMap[id] ?? id).toList(),
                  'sku': v.sku,
                  'price_override': v.priceOverride,
                  if (_stockChanged(v, options.initialVariantStock)) 'stock_quantity': v.stockQuantity,
                  'is_available': v.isAvailable,
                })
            .toList(),
      });
    }

    // Option photos can only be attached once the option exists on the server.
    for (final entry in options.pendingImages.entries) {
      final optionId = entry.key > 0 ? entry.key : optionIdMap[entry.key];
      if (optionId == null) continue;
      final photo = await http.MultipartFile.fromPath('image', entry.value.path);
      await api.postMultipart('/merchant/menu/options/$optionId/image', {}, files: [photo]);
    }
  }

  static bool _stockChanged(MenuItemVariant v, Map<int, int?> initial) =>
      v.id <= 0 || !initial.containsKey(v.id) || initial[v.id] != v.stockQuantity;

  /// New groups and options are sent without an id, since the server rejects temporary ids.
  static List<Map<String, dynamic>> _groupsPayload(List<MenuItemOptionGroup> groups) {
    return [
      for (var gi = 0; gi < groups.length; gi++)
        {
          'id': groups[gi].id > 0 ? groups[gi].id : null,
          'template_key': groups[gi].templateKey,
          'name': groups[gi].name,
          'display_type': groups[gi].displayType,
          'min_select': groups[gi].minSelect,
          'max_select': groups[gi].maxSelect,
          'is_variant_axis': groups[gi].isVariantAxis,
          'sort_order': gi,
          'options': [
            for (var oi = 0; oi < groups[gi].options.length; oi++)
              {
                'id': groups[gi].options[oi].id > 0 ? groups[gi].options[oi].id : null,
                'name': groups[gi].options[oi].name,
                'price_delta': groups[gi].options[oi].priceDelta,
                'swatch_hex': groups[gi].options[oi].swatchHex,
                'is_available': groups[gi].options[oi].isAvailable,
                'is_default': groups[gi].options[oi].isDefault,
                'sort_order': oi,
              },
          ],
        },
    ];
  }

  /// Maps each temporary option id to the id the server assigned. The server returns groups and
  /// options in the order they were sent (sort_order), so they are matched by position.
  static Map<int, int> _savedOptionIds(
      List<MenuItemOptionGroup> sent, List savedGroupsJson) {
    final savedGroups = savedGroupsJson.cast<Map<String, dynamic>>().toList()
      ..sort((a, b) => (a['sort_order'] as num).compareTo(b['sort_order'] as num));
    final idMap = <int, int>{};
    for (var gi = 0; gi < sent.length && gi < savedGroups.length; gi++) {
      final savedOptions = (savedGroups[gi]['options'] as List).cast<Map<String, dynamic>>().toList()
        ..sort((a, b) => (a['sort_order'] as num).compareTo(b['sort_order'] as num));
      final sentOptions = sent[gi].options;
      for (var oi = 0; oi < sentOptions.length && oi < savedOptions.length; oi++) {
        if (sentOptions[oi].id <= 0) {
          idMap[sentOptions[oi].id] = (savedOptions[oi]['id'] as num).toInt();
        }
      }
    }
    return idMap;
  }
}
