import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:core/models/item_schema.dart';
import '../api_config.dart';

class ItemSchemaCategory {
  final int id;
  final String slug;
  final String name;
  final bool isPrimary;
  final ItemSchema schema;

  const ItemSchemaCategory({
    required this.id,
    required this.slug,
    required this.name,
    required this.isPrimary,
    required this.schema,
  });
}

class ItemSchemaProvider extends ChangeNotifier {
  ItemSchema? _schema;
  final Map<int, ItemSchema> _schemaByCategory = {};
  List<ItemSchemaCategory> _categories = [];
  bool _isLoading = false;
  String? _error;
  String? _cachedToken;

  ItemSchema? get schema => _schema;
  bool get isLoading => _isLoading;
  String? get error => _error;
  List<ItemSchemaCategory> get categories => _categories;

  ItemSchema? schemaForCategory(int? categoryId) {
    if (categoryId == null) return _schema;
    if (_schemaByCategory.containsKey(categoryId)) {
      return _schemaByCategory[categoryId];
    }
    for (final c in _categories) {
      if (c.id == categoryId && c.schema != null) {
        return c.schema;
      }
    }
    return _schema;
  }

  Future<void> fetchSchema(String token, {bool forceRefresh = false}) async {
    if (_schema != null && !forceRefresh && _cachedToken == token) {
      return;
    }

    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final uri = Uri.parse('$apiBase/merchant/item-schema');
      final res = await http.get(uri, headers: {
        'Authorization': 'Bearer $token',
        'Accept': 'application/json',
      });

      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body) as Map<String, dynamic>;
        _schema = ItemSchema.fromJson(decoded);
        _schemaByCategory.clear();
        _categories = [];

        final rawCats = decoded['categories'];
        if (rawCats is List) {
          for (final c in rawCats) {
            if (c is! Map) continue;
            final id = c['id'] as int?;
            if (id == null) continue;
            final catSchema = ItemSchema.fromJson(Map<String, dynamic>.from(c));
            _schemaByCategory[id] = catSchema;
            final isPrimary = c['is_primary_equivalent'] == true ||
                c['is_primary'] == true;
            _categories.add(ItemSchemaCategory(
              id: id,
              slug: c['slug']?.toString() ?? '',
              name: c['name']?.toString() ?? '',
              isPrimary: isPrimary,
              schema: catSchema,
            ));
          }
        }

        _cachedToken = token;
      } else {
        _error = 'Failed to load category schema (${res.statusCode})';
      }
    } catch (e) {
      _error = 'Error loading item schema: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void setSchemaForTesting(ItemSchema schema) {
    _schema = schema;
    notifyListeners();
  }

  void setCategoriesForTesting(List<ItemSchemaCategory> categories) {
    _categories = categories;
    for (final c in categories) {
      if (c.schema != null) {
        _schemaByCategory[c.id] = c.schema!;
      }
    }
    notifyListeners();
  }
}
