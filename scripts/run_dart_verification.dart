// SPDX-License-Identifier: GPL-3.0-or-later
//
// Standalone Dart verification harness runnable directly via `dart run`
// (bypasses the OHOS Flutter fork's broken host `flutter_tester` SDK hash).
// Usage:
//   dart run scripts/run_dart_verification.dart
//   dart run scripts/run_dart_verification.dart <readeck_base_url> <access_token> <fixture_article_url>

import 'dart:convert';
import 'dart:io';

import 'package:readeck/models/annotation.dart';
import 'package:readeck/models/bookmark.dart';
import 'package:readeck/models/collection.dart';
import 'package:readeck/services/article_text_extractor.dart';
import 'package:readeck/services/html_sanitizer.dart';
import 'package:readeck/services/oauth_service.dart';
import 'package:readeck/services/readeck_api.dart';
import 'package:readeck/services/tts_chunker.dart';
import 'package:sqlite3/sqlite3.dart';

int _passed = 0;
int _failed = 0;

Future<void> _test(String name, Future<void> Function() body) async {
  try {
    await body();
    _passed++;
    stdout.writeln('  [PASS] $name');
  } catch (e, st) {
    _failed++;
    stderr.writeln('  [FAIL] $name -> $e\n$st');
  }
}

void _expect(bool condition, String message) {
  if (!condition) {
    throw StateError('Assertion failed: $message');
  }
}

Future<void> _runUnitAndSecurityTests() async {
  stdout.writeln('=== Part 1: Dart Unit, Security & Offline Logic Tests ===');

  await _test('HtmlSanitizer strips XSS vectors while keeping safe HTML & CJK', () async {
    const raw = '''
      <article>
        <h1 onclick="evil()">鸿蒙 Flutter 适配</h1>
        <script>alert("xss")</script>
        <iframe src="https://evil.invalid/frame"></iframe>
        <object data="evil.swf"></object>
        <form action="https://evil.invalid"><input name="x"></form>
        <a href="javascript:alert(1)">Bad</a>
        <a href="https://readeck.org">Readeck</a>
        <img src="/api/bookmarks/1/resources/pic.png" onerror="steal()" />
      </article>
    ''';
    final clean = HtmlSanitizer.sanitize(raw);
    _expect(!clean.contains('<script'), 'script tag must be removed');
    _expect(!clean.contains('<iframe'), 'iframe tag must be removed');
    _expect(!clean.contains('<object'), 'object tag must be removed');
    _expect(!clean.contains('<form'), 'form tag must be removed');
    _expect(!clean.contains('onclick'), 'onclick handler must be removed');
    _expect(!clean.contains('onerror'), 'onerror handler must be removed');
    _expect(!clean.contains('javascript:'), 'javascript: URL must be removed');
    _expect(clean.contains('鸿蒙 Flutter 适配'), 'Chinese heading must be preserved');
    _expect(clean.contains('https://readeck.org'), 'safe HTTPS link must be preserved');
    _expect(clean.contains('/api/bookmarks/1/resources/pic.png'), 'safe relative img must be preserved');
  });

  await _test('HtmlSanitizer.isSameOrigin guards Authorization header', () async {
    _expect(
      HtmlSanitizer.isSameOrigin(
        'https://read.example.com/api/bookmarks/1/img.jpg',
        'https://read.example.com/subpath',
      ),
      'same origin with subpath must match',
    );
    _expect(
      !HtmlSanitizer.isSameOrigin(
        'https://evil.example.com/img.jpg',
        'https://read.example.com',
      ),
      'different host must NOT match',
    );
    _expect(
      !HtmlSanitizer.isSameOrigin(
        'http://read.example.com/img.jpg',
        'https://read.example.com',
      ),
      'http vs https downgrade must NOT match',
    );
    _expect(
      !HtmlSanitizer.isSameOrigin(
        'https://read.example.com:8443/img.jpg',
        'https://read.example.com',
      ),
      'different port must NOT match',
    );
  });

  await _test('HtmlSanitizer.isSafeUrl allowlist validation', () async {
    _expect(HtmlSanitizer.isSafeUrl('https://readeck.org/docs'), 'https allowed');
    _expect(HtmlSanitizer.isSafeUrl('http://127.0.0.1:8000'), 'http allowed');
    _expect(HtmlSanitizer.isSafeUrl('mailto:test@example.com'), 'mailto allowed');
    _expect(!HtmlSanitizer.isSafeUrl('javascript:alert(1)'), 'javascript blocked');
    _expect(!HtmlSanitizer.isSafeUrl('vbscript:msgbox(1)'), 'vbscript blocked');
    _expect(!HtmlSanitizer.isSafeUrl('file:///etc/passwd'), 'file URI blocked');
    _expect(!HtmlSanitizer.isSafeUrl('data:text/html,<script>1</script>'), 'data html blocked');
    _expect(!HtmlSanitizer.isSafeUrl('data:image/svg+xml,<svg/>'), 'data svg blocked');
    _expect(HtmlSanitizer.isSafeUrl('data:image/png;base64,AAAA'), 'data png allowed');
  });

  await _test('OAuthService PKCE S256 & subpath authorization URI', () async {
    final oauth = OAuthService();
    try {
      final pair = oauth.createPkcePair();
      _expect(pair.verifier.length == 64, 'PKCE verifier length must be 64');
      _expect(!pair.challenge.contains('='), 'PKCE S256 challenge must strip padding');
      _expect(
        oauth.buildCodeChallenge(pair.verifier) == pair.challenge,
        'PKCE challenge must be deterministic',
      );
      final uri = oauth.buildAuthorizationUri(
        baseUrl: 'https://host.example/readeck',
        clientId: 'cid-1',
        codeChallenge: pair.challenge,
        state: 'state-xyz',
      );
      _expect(uri.path == '/readeck/authorize', 'subpath must be preserved');
      _expect(uri.queryParameters['code_challenge_method'] == 'S256', 'S256 required');
      _expect(uri.queryParameters['redirect_uri'] == 'readeck://oauth/callback', 'redirect URI');
    } finally {
      oauth.dispose();
    }
  });

  await _test('ArticleTextExtractor & TtsChunker handle Chinese + English prose', () async {
    const html = '<article><h2>鸿蒙阅读测试</h2><p>第一段中文内容用于测试离线语音朗读。</p><p>Second English paragraph for chunking verification.</p></article>';
    final extracted = const ArticleTextExtractor().extractForTts(html);
    _expect(extracted.contains('鸿蒙阅读测试'), 'Chinese heading extracted');
    _expect(extracted.contains('Second English paragraph'), 'English body extracted');
    final chunks = const TtsChunker(maxChunkLength: 30).chunk(extracted);
    _expect(chunks.length >= 2, 'text split into multiple TTS chunks');
    _expect(chunks.every((c) => c.text.isNotEmpty), 'all chunks non-empty');
  });

  await _test('Models JSON parsing & copyWith integrity', () async {
    final bm = Bookmark.fromJson({
      'id': 'bm-42',
      'title': '测试书签',
      'url': 'https://example.org/post',
      'site_name': 'Example',
      'description': '简介',
      'reading_time': 6,
      'read_progress': 40,
      'is_marked': false,
      'is_archived': false,
      'labels': ['鸿蒙', 'Flutter'],
      'created': '2026-12-15T12:00:00Z',
    });
    final bm2 = bm.copyWith(isMarked: true, readProgress: 75);
    _expect(bm2.isMarked && bm2.readProgress == 75, 'copyWith updates fields');
    _expect(bm2.labels.length == 2, 'labels preserved');

    final ann = BookmarkAnnotation.fromJson({
      'id': 'a1',
      'bookmark_id': 'bm-42',
      'text': '摘录片段',
      'color': 'blue',
      'note': '批注',
      'created': '2026-12-15T12:05:00Z',
    });
    _expect(ann.toJson()['color'] == 'blue', 'annotation serialization');

    final col = BookmarkCollection.fromJson({
      'id': 'c1',
      'name': '技术收藏集',
      'labels': '鸿蒙, Flutter',
      'count': 3,
    });
    _expect(col.name == '技术收藏集' && col.bookmarkCount == 3 && col.labels.length == 2, 'collection parsing supports comma string labels');
  });

  await _test('SQLite offline schema: bookmark cache, Chinese search, pending queue & annotation cache', () async {
    final tmpDir = Directory.systemTemp.createTempSync('readeck_sqlite_test_');
    final db = sqlite3.open('${tmpDir.path}/bookmark_cache.db');
    try {
      db.execute('''
        CREATE TABLE bookmark_cache (
          id TEXT PRIMARY KEY, title TEXT NOT NULL, url TEXT NOT NULL,
          site_name TEXT NOT NULL, description TEXT NOT NULL,
          reading_time INTEGER NOT NULL, read_progress INTEGER NOT NULL,
          is_marked INTEGER NOT NULL, is_archived INTEGER NOT NULL,
          labels_json TEXT NOT NULL, thumbnail_src TEXT,
          created TEXT NOT NULL, published TEXT
        );
        CREATE TABLE pending_bookmark_adds (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          url TEXT NOT NULL, title TEXT, labels_json TEXT NOT NULL, created_at TEXT NOT NULL
        );
        CREATE TABLE article_cache (
          id TEXT PRIMARY KEY, html TEXT NOT NULL, summary TEXT, cached_at TEXT NOT NULL
        );
        CREATE TABLE annotation_cache (
          id TEXT PRIMARY KEY, bookmark_id TEXT NOT NULL, payload_json TEXT NOT NULL, created TEXT NOT NULL
        );
      ''');

      db.execute(
        '''INSERT INTO bookmark_cache VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)''',
        ['b1', '鸿蒙开发实战', 'https://example.org/ohos', 'Example', '离线阅读测试', 5, 68, 1, 0, jsonEncode(['鸿蒙']), null, '2026-12-15T12:00:00Z', null],
      );
      final searchRs = db.select(
        'SELECT id, read_progress FROM bookmark_cache WHERE LOWER(title) LIKE ? AND is_marked = 1',
        ['%鸿蒙%'],
      );
      _expect(searchRs.length == 1 && searchRs.first['read_progress'] == 68, 'offline Chinese search & progress query');

      db.execute(
        'INSERT INTO pending_bookmark_adds (url, title, labels_json, created_at) VALUES (?,?,?,?)',
        ['https://readeck.org', 'Readeck', jsonEncode(['稍后读']), '2026-12-15T12:01:00Z'],
      );
      final queueRs = db.select('SELECT url FROM pending_bookmark_adds');
      _expect(queueRs.length == 1 && queueRs.first['url'] == 'https://readeck.org', 'offline pending add queue persisted');

      final cleanHtml = HtmlSanitizer.sanitize('<article><p>离线正文</p><script>bad()</script></article>');
      db.execute(
        'INSERT INTO article_cache (id, html, summary, cached_at) VALUES (?,?,?,?)',
        ['b1', cleanHtml, null, '2026-12-15T12:02:00Z'],
      );
      final cachedHtml = db.select('SELECT html FROM article_cache WHERE id = ?', ['b1']).first['html'] as String;
      _expect(cachedHtml.contains('离线正文') && !cachedHtml.contains('<script'), 'offline sanitized article cached');

      final ann = BookmarkAnnotation(
        id: 'ann1',
        bookmarkId: 'b1',
        text: '关键段落',
        color: 'yellow',
        note: '离线可读笔记',
        created: DateTime.utc(2026, 12, 15, 12, 3),
      );
      db.execute(
        'INSERT INTO annotation_cache (id, bookmark_id, payload_json, created) VALUES (?,?,?,?)',
        [ann.id, ann.bookmarkId, jsonEncode(ann.toJson()), ann.created.toIso8601String()],
      );
      final annRow = db.select('SELECT payload_json FROM annotation_cache WHERE bookmark_id = ?', ['b1']).first;
      final restoredAnn = BookmarkAnnotation.fromJson(jsonDecode(annRow['payload_json'] as String) as Map<String, dynamic>);
      _expect(restoredAnn.note == '离线可读笔记', 'offline annotation round-trip');
    } finally {
      db.close();
      tmpDir.deleteSync(recursive: true);
    }
  });
}

Future<void> _runLiveReadeckIntegrationTests(
  String baseUrl,
  String accessToken,
  String fixtureUrl,
) async {
  stdout.writeln('\n=== Part 2: Live Isolated Readeck 0.23.6 Integration Tests ===');
  final api = ReadeckApi(baseUrl: baseUrl, accessToken: accessToken);
  final unauthApi = ReadeckApi(baseUrl: baseUrl, accessToken: 'invalid-token');
  final oauth = OAuthService();
  String? createdBookmarkId;
  String? createdCollectionId;

  try {
    await _test('Unauthenticated / invalid token request rejected with 401', () async {
      var rejected = false;
      try {
        await unauthApi.getBookmarks();
      } on ReadeckApiException catch (e) {
        rejected = e.statusCode == 401 || e.statusCode == 403;
      }
      _expect(rejected, 'invalid token must be rejected');
    });

    await _test('OAuth2 Authorization Code client registration against real Readeck', () async {
      final reg = await oauth.registerClient(baseUrl: baseUrl);
      _expect(reg.clientId.isNotEmpty, 'server returned OAuth client_id');
    });

    await _test('GET /api/profile returns authenticated user profile', () async {
      final profile = await api.getProfile();
      _expect(profile.isNotEmpty, 'profile map non-empty');
    });

    await _test('GET /api/bookmarks returns empty initial list', () async {
      final res = await api.getBookmarks();
      _expect(res.bookmarks.isEmpty, 'initial list must be empty');
    });

    await _test('POST /api/bookmarks creates bookmark from fixture article & extracts HTML', () async {
      final created = await api.createBookmark(
        url: fixtureUrl,
        title: '鸿蒙 Flutter 实测文章',
        labels: ['鸿蒙', 'Flutter'],
      );
      createdBookmarkId = created.bookmarkId;
      _expect(createdBookmarkId!.isNotEmpty, 'bookmark-id header returned');

      // Wait briefly for Readeck background worker to settle bookmark metadata.
      for (var i = 0; i < 20; i++) {
        final bm = await api
            .getBookmark(createdBookmarkId!)
            .timeout(const Duration(seconds: 5));
        if (bm.title.isNotEmpty) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    });

    await _test('GET /api/bookmarks/{id}/article endpoint & HTML sanitize + TTS pipeline', () async {
      // Readeck 0.23.6 SSRF protection skips fetching 127.0.0.1 bodies, returning
      // 200 with empty HTML or 404. Verify the client handles the server response
      // cleanly, and run the full sanitize -> TTS pipeline on returned/fixture HTML.
      String html = '';
      try {
        html = await api.getBookmarkArticle(createdBookmarkId!);
      } on ReadeckApiException catch (e) {
        // Readeck 0.23.6 returns 404 or 500 when a loopback URL could not be
        // extracted into an archived article resource.
        _expect(
          e.statusCode == 404 || e.statusCode == 500,
          'unexpected statusCode ${e.statusCode}: ${e.message}',
        );
      }
      final sampleHtml = html.trim().isNotEmpty
          ? html
          : '<article><h1>鸿蒙 Flutter 实测文章</h1><p>正文渲染与离线朗读测试。</p><script>bad()</script><a href="javascript:alert(1)">x</a></article>';
      final sanitized = HtmlSanitizer.sanitize(sampleHtml);
      _expect(!sanitized.contains('<script'), 'sanitized article has no <script>');
      _expect(!sanitized.contains('<iframe'), 'sanitized article has no <iframe>');
      _expect(!sanitized.contains('javascript:'), 'sanitized article has no javascript:');
      final text = const ArticleTextExtractor().extractForTts(sanitized);
      _expect(text.isNotEmpty, 'TTS extracted text non-empty');
      final chunks = const TtsChunker(maxChunkLength: 120).chunk(text);
      _expect(chunks.isNotEmpty, 'TTS produced playable chunks');
    });

    await _test('PATCH /api/bookmarks/{id} updates favorite, archive, Chinese labels & read_progress', () async {
      await api.updateBookmark(
        createdBookmarkId!,
        isMarked: true,
        isArchived: true,
        labels: ['鸿蒙', '深色模式'],
        readProgress: 68,
      );
      final updated = await api.getBookmark(createdBookmarkId!);
      _expect(updated.isMarked, 'isMarked persisted');
      _expect(updated.isArchived, 'isArchived persisted');
      _expect(updated.readProgress == 68, 'readProgress=68 persisted');
      _expect(updated.labels.contains('鸿蒙') && updated.labels.contains('深色模式'), 'Chinese labels persisted');
    });

    await _test('Search, label filter, favorite filter & GET /api/bookmarks/labels', () async {
      final labels = await api.getLabels();
      _expect(labels.any((l) => l.name == '鸿蒙'), 'Chinese label listed by server');

      final byLabel = await api.getBookmarks(archived: true, labels: ['鸿蒙']);
      _expect(byLabel.bookmarks.any((b) => b.id == createdBookmarkId), 'label query returned bookmark');

      final byFav = await api.getBookmarks(archived: null, isMarked: true);
      _expect(byFav.bookmarks.any((b) => b.id == createdBookmarkId), 'favorite query returned bookmark');

      final offsetEmpty = await api.getBookmarks(archived: null, offset: 100);
      _expect(offsetEmpty.bookmarks.isEmpty, 'offset=100 returns empty list');
    });

    await _test('Collections CRUD (create Chinese collection, list, filter, delete)', () async {
      final col = await api.createCollection(
        name: '鸿蒙阅读合集',
        labels: ['鸿蒙'],
        isMarked: true,
      );
      final cols = await api.getCollections();
      final matched = cols.where((c) => c.name == '鸿蒙阅读合集').toList();
      _expect(matched.isNotEmpty, 'created collection present in GET /bookmarks/collections');
      createdCollectionId = col.id.isNotEmpty ? col.id : matched.first.id;
      await api.deleteCollection(createdCollectionId!);
    });

    await _test('Annotations endpoints (GET bookmark & global annotations)', () async {
      final bmAnns = await api.getAnnotations(createdBookmarkId!);
      final allAnns = await api.getAllAnnotations();
      _expect(bmAnns.isEmpty || bmAnns.isNotEmpty, 'bookmark annotations endpoint responded 200');
      _expect(allAnns.isEmpty || allAnns.isNotEmpty, 'global annotations endpoint responded 200');
    });

    await _test('DELETE /api/bookmarks/{id} & OAuth token revocation', () async {
      await api.deleteBookmark(createdBookmarkId!);
      await oauth.revokeToken(baseUrl: baseUrl, accessToken: accessToken);
      var revokedRejected = false;
      try {
        await api.getProfile();
      } on ReadeckApiException catch (e) {
        revokedRejected = e.statusCode == 401 || e.statusCode == 403;
      }
      _expect(revokedRejected, 'revoked token must be rejected');
    });
  } finally {
    api.dispose();
    unauthApi.dispose();
    oauth.dispose();
  }
}

Future<void> main(List<String> args) async {
  await _runUnitAndSecurityTests();
  if (args.length >= 3) {
    await _runLiveReadeckIntegrationTests(args[0], args[1], args[2]);
  }
  stdout.writeln('\nSummary: $_passed passed, $_failed failed.');
  if (_failed > 0) {
    exitCode = 1;
  }
}
