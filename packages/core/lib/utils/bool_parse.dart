/// Loosely coerces an API value that represents a boolean flag.
///
/// Some backend responses send booleans as JSON `true`/`false`, others as
/// `1`/`0`, or as the strings `'1'`/`'0'`/`'true'`/`'false'`. This treats
/// any of `true`, `1`, `'1'`, or `'true'` as true; everything else as false.
bool parseLooseBool(dynamic value) {
  return value == true || value == 1 || value == '1' || value == 'true';
}

/// Whether a menu item / order item requires kitchen or artisan prep time,
/// based on its metadata (or item snapshot) map.
///
/// Shared by `MenuItem.requiresPrep` and `MerchantOrderItem.requiresPrep`,
/// which apply identical `requires_prep` / `prep_time_minutes` /
/// `prep_minutes` lookup rules to their respective metadata maps.
bool resolveRequiresPrep(Map<String, dynamic>? metadata) {
  if (metadata != null) {
    if (metadata.containsKey('requires_prep')) {
      final val = metadata['requires_prep'];
      return val == true ||
          val?.toString() == '1' ||
          val?.toString() == 'true';
    }
    if (metadata.containsKey('prep_time_minutes') ||
        metadata.containsKey('prep_minutes')) {
      final pm = int.tryParse(
          (metadata['prep_time_minutes'] ?? metadata['prep_minutes'])
                  ?.toString() ??
              '');
      if (pm != null && pm == 0) return false;
    }
  }
  return true;
}
