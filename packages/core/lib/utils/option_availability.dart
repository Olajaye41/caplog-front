import '../models/menu_item.dart';
import '../models/menu_item_option.dart';

class OptionAvailability {
  /// Check if a specific option is selectable given currentSelection.
  static bool isSelectable(
    MenuItem item,
    Set<int> currentSelection,
    int optionId,
  ) {
    // Find which group this option belongs to
    MenuItemOptionGroup? targetGroup;
    MenuItemOption? targetOption;

    for (final group in item.optionGroups) {
      for (final opt in group.options) {
        if (opt.id == optionId) {
          targetGroup = group;
          targetOption = opt;
          break;
        }
      }
      if (targetGroup != null) break;
    }

    if (targetOption == null) return false;
    if (!targetOption.isAvailable) return false;

    // Non-axis groups depend only on their own is_available
    if (targetGroup == null || !targetGroup.isVariantAxis) {
      return targetOption.isAvailable;
    }

    // If item has no variants, depend on targetOption.isAvailable
    if (item.variants.isEmpty) {
      return targetOption.isAvailable;
    }

    // Identify other axis values already selected (excluding options from targetGroup)
    final otherSelectedAxisOptionIds = <int>{};
    for (final group in item.optionGroups) {
      if (group.id == targetGroup.id || !group.isVariantAxis) continue;
      for (final opt in group.options) {
        if (currentSelection.contains(opt.id)) {
          otherSelectedAxisOptionIds.add(opt.id);
        }
      }
    }

    // An axis value v in group G can be selected if some variant with is_available: true
    // contains v and every other axis value already selected.
    for (final variant in item.variants) {
      if (!variant.isAvailable) continue;
      if (variant.stockQuantity != null && variant.stockQuantity! <= 0) continue;

      if (variant.optionIds.contains(optionId)) {
        final containsAllOther = otherSelectedAxisOptionIds.every(
          (otherId) => variant.optionIds.contains(otherId),
        );
        if (containsAllOther) {
          return true;
        }
      }
    }

    return false;
  }

  /// Resolve the variant for the current selection, if all axis groups have a selection.
  static MenuItemVariant? variantFor(
    MenuItem item,
    Set<int> currentSelection,
  ) {
    if (item.variants.isEmpty) return null;

    final axisGroups = item.optionGroups.where((g) => g.isVariantAxis).toList();
    if (axisGroups.isEmpty) return null;

    // Check if every axis group has a selected option in currentSelection
    final selectedAxisIds = <int>[];
    for (final group in axisGroups) {
      final selectedInGroup = group.options
          .where((o) => currentSelection.contains(o.id))
          .toList();
      if (selectedInGroup.isEmpty) {
        return null; // Not all axes selected yet
      }
      selectedAxisIds.add(selectedInGroup.first.id);
    }

    selectedAxisIds.sort();

    for (final variant in item.variants) {
      final variantIds = List<int>.from(variant.optionIds)..sort();
      if (_listEquals(variantIds, selectedAxisIds)) {
        return variant;
      }
    }

    return null;
  }

  static bool _listEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
