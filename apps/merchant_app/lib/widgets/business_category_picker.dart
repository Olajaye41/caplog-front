import 'package:flutter/material.dart';
import 'package:core/theme.dart';

/// Multi-select for a merchant's business categories (up to [maxSelected]).
///
/// [selectedIds] is ordered: the first entry is the primary category. Deselecting the
/// primary promotes the next one. [categories] are the raw `/merchant-categories` rows.
class BusinessCategoryPicker extends StatelessWidget {
  final List<dynamic> categories;
  final List<int> selectedIds;
  final ValueChanged<List<int>> onChanged;

  /// Categories the merchant already held when the screen opened. Adding a restricted
  /// category outside this set sends an approved account back to review.
  final List<int> initialIds;
  final bool warnOnRestrictedAdd;
  final int maxSelected;

  const BusinessCategoryPicker({
    super.key,
    required this.categories,
    required this.selectedIds,
    required this.onChanged,
    this.initialIds = const [],
    this.warnOnRestrictedAdd = false,
    this.maxSelected = 3,
  });

  static int? _id(dynamic c) => c is Map ? int.tryParse(c['id']?.toString() ?? '') : null;

  /// Ordered category IDs (primary first) from a merchant payload. Falls back to the
  /// legacy `business_category_id` for responses without `categories`.
  static List<int> idsFromMerchant(Map merchant) {
    final raw = merchant['categories'];
    final primaryId = int.tryParse(merchant['business_category_id']?.toString() ?? '');
    if (raw is List && raw.isNotEmpty) {
      // `is_primary_equivalent` is present on item-schema responses;
      // `business_category_id` covers profile responses that don't add that flag.
      bool isPrimaryFlag(dynamic item) {
        if (item is! Map) return false;
        if (item['is_primary'] == true || item['is_primary_equivalent'] == true) return true;
        final id = int.tryParse(item['id']?.toString() ?? '');
        return id != null && id == primaryId;
      }
      final sorted = List<dynamic>.from(raw)
        ..sort((a, b) => (isPrimaryFlag(b) ? 1 : 0).compareTo(isPrimaryFlag(a) ? 1 : 0));
      return sorted.map(_id).whereType<int>().toList();
    }
    return primaryId == null ? [] : [primaryId];
  }

  static bool _restricted(dynamic c) {
    final v = c is Map ? c['requires_approval'] : null;
    return v == true || v == 1 || v == '1' || v == 'true';
  }

  @override
  Widget build(BuildContext context) {
    final addedRestricted = categories
        .where((c) {
          final id = _id(c);
          return id != null && selectedIds.contains(id) && !initialIds.contains(id) && _restricted(c);
        })
        .map((c) => c['name'].toString())
        .toList();
    final atLimit = selectedIds.length >= maxSelected;
    final knownIds = categories.map(_id).whereType<int>().toSet();

    return FormField<List<int>>(
      initialValue: selectedIds,
      validator: (_) => selectedIds.isEmpty ? 'Select at least one category' : null,
      builder: (field) => InputDecorator(
        decoration: InputDecoration(
          labelText: 'Business Categories',
          prefixIcon: const Icon(Icons.category_outlined),
          helperText: 'Pick up to $maxSelected. The first one you pick is your primary category.',
          helperMaxLines: 2,
          errorText: field.errorText,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
              ...categories.map((c) {
                final id = _id(c);
                if (id == null) return const SizedBox.shrink();
                final selected = selectedIds.contains(id);
                final isPrimary = selectedIds.isNotEmpty && selectedIds.first == id;
                return FilterChip(
                  key: ValueKey('business-category-$id'),
                  label: Text(isPrimary ? '${c['name']} · Primary' : c['name'].toString()),
                  selected: selected,
                  onSelected: (!selected && atLimit)
                      ? null
                      : (_) {
                          final next = List<int>.from(selectedIds);
                          if (next.contains(id)) {
                            next.remove(id);
                          } else if (next.length < maxSelected) {
                            next.add(id);
                          }
                          onChanged(next);
                          field.didChange(next);
                        },
                  selectedColor: AppTheme.primarySoft,
                  checkmarkColor: AppTheme.primary,
                );
              }),
              // A category the store still has but the server no longer lists (e.g. retired). It can
              // be removed, but its name is unknown, so it is not shown as a normal choice.
              // Only when the list loaded: an empty list means the request failed, not that they are gone.
              for (final id in categories.isEmpty ? const <int>[] : selectedIds.where((id) => !knownIds.contains(id)))
                FilterChip(
                  key: ValueKey('business-category-$id'),
                  label: const Text('Unavailable category'),
                  selected: true,
                  onSelected: (_) {
                    final next = List<int>.from(selectedIds)..remove(id);
                    onChanged(next);
                    field.didChange(next);
                  },
                  selectedColor: AppTheme.warningLight,
                  checkmarkColor: AppTheme.warningInk,
                ),
              ],
            ),
            if (warnOnRestrictedAdd && addedRestricted.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.warningLight,
                  borderRadius: BorderRadius.circular(AppTheme.rSm),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.info_outline_rounded, color: AppTheme.warningInk, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${addedRestricted.join(', ')} needs approval. Saving will send your '
                        'store back to review, and it will be hidden from customers until approved.',
                        style: const TextStyle(color: AppTheme.warningInk, fontSize: 13, height: 1.4),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
