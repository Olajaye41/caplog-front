import 'package:collection/collection.dart';

/// Utility for extracting strongly typed values from nested [Navigator] arguments.
///
/// The reader walks every map/list inside the provided [raw] arguments so data can
/// be pulled from either the top-level payload or nested structures like `ride.driver`.
class RouteArgsReader {
  RouteArgsReader(dynamic raw) {
    _collect(raw);
  }

  final List<Map<dynamic, dynamic>> _contexts = [];

  /// Returns the first non-null string found for any of the provided keys.
  String? string(Iterable<String> keys) => _read(keys, _stringFrom);

  /// Returns the first non-null number (as double) found for any of the keys.
  double? number(Iterable<String> keys) => _read(keys, _doubleFrom);

  /// Returns the first non-null integer found for any of the keys.
  int? integer(Iterable<String> keys) {
    final value = number(keys);
    return value?.round();
  }

  /// Returns the first non-null map found for the provided keys.
  Map<dynamic, dynamic>? map(Iterable<String> keys) => _read(keys, _mapFrom);

  /// Returns the first non-null list found for the provided keys.
  List<dynamic>? list(Iterable<String> keys) => _read(keys, _listFrom);

  /// Returns the first boolean found for the provided keys.
  bool? boolean(Iterable<String> keys) => _read(keys, _boolFrom);

  T? _read<T>(Iterable<String> keys, T? Function(dynamic value) parser) {
    for (final key in keys) {
      for (final ctx in _contexts) {
        final value = _valueForPath(ctx, key);
        final parsed = parser(value);
        if (parsed != null) {
          return parsed;
        }
      }
    }
    return null;
  }

  void _collect(dynamic raw) {
    if (raw == null) return;
    if (raw is RouteArgsReader) return;
    if (raw is Map) {
      // Prevent processing the same map multiple times.
      if (_contexts.contains(raw)) return;
      _contexts.add(raw);
      for (final entry in raw.entries) {
        _collect(entry.value);
      }
      return;
    }
    if (raw is Iterable) {
      for (final item in raw) {
        _collect(item);
      }
    }
  }

  static String? _stringFrom(dynamic value) {
    if (value == null) return null;
    if (value is String) {
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }
    if (value is bool) return value ? 'true' : 'false';
    if (value is num) return value.toString();
    return null;
  }

  static double? _doubleFrom(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    if (value is String) {
      final normalized = value.replaceAll(RegExp(r'[^0-9\.\-]'), '');
      return double.tryParse(normalized);
    }
    return null;
  }

  static Map<dynamic, dynamic>? _mapFrom(dynamic value) {
    if (value is Map) return value;
    if (value is Iterable<Map>) {
      return value.firstOrNull;
    }
    return null;
  }

  static List<dynamic>? _listFrom(dynamic value) {
    if (value is List) return value;
    if (value is Iterable) return value.toList();
    return null;
  }

  static bool? _boolFrom(dynamic value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final normalized = value.trim().toLowerCase();
      if (normalized.isEmpty) return null;
      if (['true', 'yes', 'y', 'on'].contains(normalized)) return true;
      if (['false', 'no', 'n', 'off'].contains(normalized)) return false;
      final numeric = double.tryParse(normalized);
      if (numeric != null) return numeric != 0;
    }
    return null;
  }

  dynamic _valueForPath(Map<dynamic, dynamic> ctx, String key) {
    if (!key.contains('.')) {
      if (ctx.containsKey(key)) return ctx[key];
      // Fallback for camel vs snake case when we have a flattened payload.
      for (final entry in ctx.entries) {
        if (entry.key.toString().toLowerCase() == key.toLowerCase()) {
          return entry.value;
        }
      }
      return null;
    }

    dynamic current = ctx;
    final segments = key.split('.');
    for (final segment in segments) {
      if (current is Map) {
        if (current.containsKey(segment)) {
          current = current[segment];
          continue;
        }
        final match = current.entries.firstWhereOrNull(
          (entry) =>
              entry.key.toString().toLowerCase() == segment.toLowerCase(),
        );
        current = match?.value;
      } else if (current is List) {
        final index = int.tryParse(segment);
        if (index == null || index < 0 || index >= current.length) {
          current = null;
        } else {
          current = current[index];
        }
      } else {
        current = null;
      }
      if (current == null) break;
    }
    return current;
  }
}
