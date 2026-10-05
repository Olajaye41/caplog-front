import '../config.dart';

/// Resolves media and avatar URLs relative to the API host and rewrites
/// loopback or legacy storage paths into valid media endpoints.
String? resolveMediaUrl(String? raw, {String? baseUrl}) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;

  final base = baseUrl ?? CoreConfig.apiBase;
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.host.isEmpty) return trimmed;
    final api = Uri.parse(base);
    if (shouldRewriteHost(uri.host, api.host) || uri.scheme != api.scheme) {
      return replaceHost(uri, apiHost(base));
    }
    if (uri.path.startsWith('/storage/')) {
      return '${apiHost(base)}/media/${uri.path.substring('/storage/'.length)}';
    }
    return trimmed;
  }

  final host = apiHost(base);
  final normalized = normalizeMediaPath(trimmed);
  if (normalized.startsWith('/')) return '$host$normalized';
  if (normalized.startsWith('storage/')) return '$host/$normalized';
  return '$host/$normalized';
}

/// Checks if a hostname points to a local loopback address.
bool isLoopbackHost(String host) {
  final normalized = host.toLowerCase();
  return normalized == 'localhost' ||
      normalized == '127.0.0.1' ||
      normalized == '0.0.0.0';
}

/// Determines whether an image URL's host should be rewritten to match the active API host.
bool shouldRewriteHost(String host, String apiHost) {
  final normalized = host.toLowerCase();
  final apiNormalized = apiHost.toLowerCase();
  return isLoopbackHost(host) ||
      normalized == apiNormalized ||
      normalized.endsWith('caplogdeliveries.com');
}

/// Normalizes various legacy storage path prefixes into standardized media paths.
String normalizeMediaPath(String path) {
  var value = path;
  if (value.startsWith('public/')) {
    value = value.substring('public/'.length);
  }
  if (value.startsWith('storage/app/public/')) {
    value = value.substring('storage/app/public/'.length);
  }
  if (value.startsWith('app/public/')) {
    value = value.substring('app/public/'.length);
  }
  if (value.startsWith('storage/public/')) {
    value = value.substring('storage/public/'.length);
  }
  if (value.startsWith('/storage/')) {
    value = '/media/${value.substring('/storage/'.length)}';
  } else if (value.startsWith('storage/')) {
    value = 'media/${value.substring('storage/'.length)}';
  }
  return value;
}

/// Extracts scheme://host[:port] from an API base URL.
String apiHost(String baseUrl) {
  final uri = Uri.parse(baseUrl);
  final port = uri.hasPort ? ':${uri.port}' : '';
  return '${uri.scheme}://${uri.host}$port';
}

/// Replaces the host and scheme in an existing URI with a new base prefix.
String replaceHost(Uri uri, String base) {
  final suffix = uri.hasPort ? ':${uri.port}' : '';
  final original = '${uri.scheme}://${uri.host}$suffix';
  return uri.toString().replaceFirst(original, base);
}
