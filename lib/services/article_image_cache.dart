// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/auth_session.dart';
import 'html_sanitizer.dart';

/// Disk-backed image cache for offline reading and authenticated Readeck
/// resources. Authorization headers are sent strictly to same-origin hosts.
class ArticleImageCache {
  static final ArticleImageCache instance = ArticleImageCache();

  final http.Client _client;
  final Map<String, Uint8List> _memoryCache = {};
  static const int _maxMemoryEntries = 64;
  static const int _maxImageBytes = 12 * 1024 * 1024;

  ArticleImageCache({http.Client? client}) : _client = client ?? http.Client();

  Future<Directory> _cacheDir() async {
    final base = await getApplicationCacheDirectory();
    final dir = Directory('${base.path}/readeck_images');
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  String _keyForUrl(String url) =>
      sha256.convert(utf8.encode(url)).toString();

  Future<Uint8List?> fetchImageBytes(
    String rawUrl, {
    required AuthSession session,
  }) async {
    final resolved = HtmlSanitizer.resolveUrl(rawUrl, session.baseUrl);
    if (resolved.isEmpty || !HtmlSanitizer.isSafeUrl(resolved)) {
      return null;
    }

    final key = _keyForUrl(resolved);
    final memHit = _memoryCache[key];
    if (memHit != null) return memHit;

    try {
      final dir = await _cacheDir();
      final file = File('${dir.path}/$key.img');
      if (file.existsSync()) {
        final bytes = await file.readAsBytes();
        if (bytes.isNotEmpty) {
          _remember(key, bytes);
          return bytes;
        }
      }

      final uri = Uri.tryParse(resolved);
      if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
        return null;
      }

      final headers = <String, String>{};
      if (HtmlSanitizer.isSameOrigin(resolved, session.baseUrl)) {
        headers['Authorization'] = 'Bearer ${session.accessToken}';
      }

      final response = await _client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200 ||
          response.bodyBytes.isEmpty ||
          response.bodyBytes.length > _maxImageBytes) {
        return null;
      }

      final bytes = response.bodyBytes;
      _remember(key, bytes);
      try {
        await file.writeAsBytes(bytes, flush: true);
      } catch (_) {
        // Disk cache write is best-effort.
      }
      return bytes;
    } catch (_) {
      return null;
    }
  }

  void _remember(String key, Uint8List bytes) {
    if (_memoryCache.length >= _maxMemoryEntries) {
      _memoryCache.remove(_memoryCache.keys.first);
    }
    _memoryCache[key] = bytes;
  }

  Future<int> getCacheBytes() async {
    try {
      final dir = await _cacheDir();
      if (!dir.existsSync()) return 0;
      var total = 0;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File) {
          total += await entity.length();
        }
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  Future<void> clearCache() async {
    _memoryCache.clear();
    try {
      final dir = await _cacheDir();
      if (dir.existsSync()) {
        await for (final entity in dir.list(followLinks: false)) {
          await entity.delete(recursive: true);
        }
      }
    } catch (_) {
      // Best-effort clear.
    }
  }
}
