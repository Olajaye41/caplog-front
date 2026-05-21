Map<String, dynamic> safeMap([dynamic value]) {
  if (value == null) {
    return const <String, dynamic>{};
  }

  if (value is Map<String, dynamic>) {
    return value;
  }

  if (value is Map) {
    return Map<String, dynamic>.fromEntries(
      value.entries.map((entry) => MapEntry(entry.key.toString(), entry.value)),
    );
  }

  return const <String, dynamic>{};
}
