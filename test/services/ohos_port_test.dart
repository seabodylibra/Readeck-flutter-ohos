// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:readeck/models/annotation.dart';
import 'package:readeck/models/auth_session.dart';
import 'package:readeck/models/bookmark.dart';
import 'package:readeck/models/collection.dart';
import 'package:readeck/models/reading_preferences.dart';
import 'package:readeck/ohos/ohos_bridge.dart';
import 'package:readeck/ohos/ohos_secure_storage.dart';
import 'package:readeck/services/html_sanitizer.dart';

void main() {
  group('HtmlSanitizer security checks', () {
    test('strips script, iframe, inline handlers, and javascript URLs', () {
      const malicious = '''
        <article>
          <h1 onclick="alert(1)">安全测试</h1>
          <script>fetch("https://evil.example/steal")</script>
          <iframe src="https://evil.example/frame"></iframe>
          <a href="javascript:alert(1)">Bad link</a>
          <a href="https://readeck.org/docs">Good link</a>
          <img src="/api/bookmarks/1/resources/a.png" onerror="alert(2)" />
        </article>
      ''';
      final clean = HtmlSanitizer.sanitize(malicious);
      expect(clean, isNot(contains('<script')));
      expect(clean, isNot(contains('<iframe')));
      expect(clean, isNot(contains('onclick')));
      expect(clean, isNot(contains('onerror')));
      expect(clean, isNot(contains('javascript:')));
      expect(clean, contains('安全测试'));
      expect(clean, contains('https://readeck.org/docs'));
      expect(clean, contains('/api/bookmarks/1/resources/a.png'));
    });

    test('strips redundant leading h1 matching bookmark title', () {
      const html = '<article><h1>How to fix your life</h1><p>Body text</p></article>';
      final stripped = HtmlSanitizer.sanitize(
        html,
        stripDuplicateTitle: 'How to fix your life',
      );
      expect(stripped, isNot(contains('<h1')));
      expect(stripped, contains('Body text'));

      final kept = HtmlSanitizer.sanitize(
        html,
        stripDuplicateTitle: 'Different title',
      );
      expect(kept, contains('<h1>How to fix your life</h1>'));
    });

    test('enforces strict same-origin check for Authorization headers', () {
      expect(
        HtmlSanitizer.isSameOrigin(
          'https://notes.example.com/api/bookmarks/1/img.png',
          'https://notes.example.com/readeck',
        ),
        isTrue,
      );
      expect(
        HtmlSanitizer.isSameOrigin(
          'https://cdn.other.com/img.png',
          'https://notes.example.com',
        ),
        isFalse,
      );
      expect(
        HtmlSanitizer.isSameOrigin(
          'http://notes.example.com/img.png',
          'https://notes.example.com',
        ),
        isFalse,
      );
      expect(
        HtmlSanitizer.isSameOrigin(
          'https://notes.example.com:8443/img.png',
          'https://notes.example.com',
        ),
        isFalse,
      );
    });
  });

  group('OhosShareBridge URL extraction', () {
    test('extracts HTTP URL and title hint from HarmonyOS share payload', () {
      const shared = '鸿蒙 Flutter 适配指南 https://example.com/ohos/guide，推荐阅读';
      final url = OhosShareBridge.extractFirstHttpUrl(shared);
      expect(url, 'https://example.com/ohos/guide');
      final title = OhosShareBridge.extractTitleHint(shared, url!);
      expect(title, contains('鸿蒙 Flutter 适配指南'));
    });

    test('rejects non-HTTP schemes', () {
      expect(OhosShareBridge.extractFirstHttpUrl('javascript:alert(1)'), isNull);
      expect(OhosShareBridge.extractFirstHttpUrl('file:///etc/passwd'), isNull);
    });
  });

  group('Models & privacy defaults', () {
    test('AI summarization is disabled by default', () {
      const prefs = ReadingPreferences();
      expect(prefs.aiSummaryEnabled, isFalse);

      final roundTrip = ReadingPreferences.fromJson(prefs.toJson());
      expect(roundTrip.aiSummaryEnabled, isFalse);
      expect(roundTrip.readerFontSize, prefs.readerFontSize);
    });

    test('Bookmark copyWith and Annotation/Collection JSON parsing', () {
      final bookmark = Bookmark.fromJson({
        'id': 'bm-1',
        'title': '测试文章',
        'url': 'https://example.com/a',
        'site_name': 'Example',
        'description': 'desc',
        'reading_time': 4,
        'read_progress': 25,
        'is_marked': false,
        'is_archived': false,
        'labels': ['鸿蒙', 'Flutter'],
        'created': '2026-12-15T10:00:00Z',
      });
      final updated = bookmark.copyWith(isMarked: true, readProgress: 80);
      expect(updated.isMarked, isTrue);
      expect(updated.readProgress, 80);
      expect(updated.labels, ['鸿蒙', 'Flutter']);

      final annotation = BookmarkAnnotation.fromJson({
        'id': 'ann-1',
        'bookmark_id': 'bm-1',
        'text': '关键摘录',
        'color': 'green',
        'note': '我的笔记',
        'created': '2026-12-15T10:05:00Z',
      });
      expect(annotation.color, 'green');
      expect(annotation.note, '我的笔记');

      final collection = BookmarkCollection.fromJson({
        'id': 'col-1',
        'name': '鸿蒙开发',
        'labels': ['鸿蒙'],
        'count': 5,
      });
      expect(collection.name, '鸿蒙开发');
      expect(collection.bookmarkCount, 5);
    });
  });

  group('OhosSecureStorageBridge MethodChannel contract', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test('read/write/delete bypass flutter_secure_storage platform check', () async {
      final store = <String, String>{};
      const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        final args = (call.arguments as Map).cast<String, dynamic>();
        final key = args['key'] as String;
        switch (call.method) {
          case 'write':
            store[key] = args['value'] as String;
            return null;
          case 'read':
            return store[key];
          case 'delete':
            store.remove(key);
            return null;
          default:
            return null;
        }
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      const bridge = OhosSecureStorageBridge();
      const session = AuthSession(
        baseUrl: 'https://readeck.example.com',
        accessToken: 'tok-123',
        scope: 'bookmarks:read',
      );
      expect(await bridge.read(key: 'base_url'), isNull);
      await bridge.write(key: 'base_url', value: session.baseUrl);
      await bridge.write(key: 'access_token', value: session.accessToken);
      expect(await bridge.read(key: 'base_url'), session.baseUrl);
      expect(await bridge.read(key: 'access_token'), session.accessToken);
      await bridge.delete(key: 'access_token');
      expect(await bridge.read(key: 'access_token'), isNull);
    });
  });
}
