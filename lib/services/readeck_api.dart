// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/annotation.dart';
import '../models/auth_session.dart';
import '../models/bookmark.dart';
import '../models/collection.dart';

class BookmarksResponse {
  final List<Bookmark> bookmarks;
  final int totalCount;

  const BookmarksResponse({required this.bookmarks, required this.totalCount});
}

class BookmarkCreateResponse {
  final String bookmarkId;

  const BookmarkCreateResponse({required this.bookmarkId});
}

class LabelInfo {
  final String name;
  final int count;

  const LabelInfo({required this.name, required this.count});

  factory LabelInfo.fromJson(Map<String, dynamic> json) {
    return LabelInfo(
      name: (json['name'] ?? '').toString(),
      count: (json['count'] as num?)?.toInt() ?? 0,
    );
  }
}

class ReadeckApiException implements Exception {
  final int statusCode;
  final String message;

  ReadeckApiException(this.statusCode, this.message);

  @override
  String toString() => 'ReadeckApiException($statusCode): $message';
}

class ReadeckApi {
  final String baseUrl;
  final String accessToken;
  final http.Client _client;

  ReadeckApi({
    required this.baseUrl,
    required this.accessToken,
    http.Client? client,
  }) : _client = client ?? http.Client();

  factory ReadeckApi.fromSession(AuthSession session, {http.Client? client}) {
    return ReadeckApi(
      baseUrl: session.baseUrl,
      accessToken: session.accessToken,
      client: client,
    );
  }

  /// Note: Do NOT send Content-Type on GET requests (Readeck 0.23.x rejects
  /// empty GET bodies when Content-Type: application/json is present).
  Map<String, String> get _headers => {
    'Authorization': 'Bearer $accessToken',
    'Accept': 'application/json',
  };

  Uri _uri(String path, [Map<String, dynamic>? queryParameters]) {
    final base = Uri.parse(baseUrl);
    final normalizedBasePath = base.path.endsWith('/') && base.path.length > 1
        ? base.path.substring(0, base.path.length - 1)
        : (base.path == '/' ? '' : base.path);
    return base.replace(
      path: '$normalizedBasePath/api$path',
      queryParameters: queryParameters,
    );
  }

  Future<Map<String, dynamic>> getProfile() async {
    final response = await _client.get(_uri('/profile'), headers: _headers);
    if (response.statusCode != 200) {
      throw ReadeckApiException(response.statusCode, response.body);
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  Future<BookmarksResponse> getBookmarks({
    int limit = 30,
    int offset = 0,
    bool? archived = false,
    bool? isMarked,
    String? search,
    List<String>? labels,
    String? collectionId,
    String? type,
    String sort = '-created',
  }) async {
    final params = <String, dynamic>{
      'limit': limit.toString(),
      'offset': offset.toString(),
      'sort': sort,
    };
    if (archived != null) {
      params['is_archived'] = archived.toString();
    }
    if (isMarked != null) {
      params['is_marked'] = isMarked.toString();
    }
    if (search != null && search.trim().isNotEmpty) {
      params['search'] = search.trim();
    }
    if (labels != null && labels.isNotEmpty) {
      params['labels'] = labels.length == 1 ? labels.first : labels;
    }
    if (collectionId != null && collectionId.trim().isNotEmpty) {
      params['collection'] = collectionId.trim();
    }
    if (type != null && type.trim().isNotEmpty) {
      params['type'] = type.trim();
    }

    final response = await _client.get(
      _uri('/bookmarks', params),
      headers: _headers,
    );

    if (response.statusCode != 200) {
      throw ReadeckApiException(response.statusCode, response.body);
    }

    final totalCount = int.tryParse(response.headers['total-count'] ?? '') ?? 0;
    final List<dynamic> body = jsonDecode(response.body) as List<dynamic>;
    final bookmarks = body
        .map((item) => Bookmark.fromJson(item as Map<String, dynamic>))
        .toList();

    return BookmarksResponse(
      bookmarks: bookmarks,
      totalCount: totalCount > 0 ? totalCount : bookmarks.length,
    );
  }

  Future<Bookmark> getBookmark(String id) async {
    final response = await _client.get(
      _uri('/bookmarks/${Uri.encodeComponent(id)}'),
      headers: _headers,
    );
    if (response.statusCode != 200) {
      throw ReadeckApiException(response.statusCode, response.body);
    }
    return Bookmark.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  Future<BookmarkCreateResponse> createBookmark({
    required String url,
    String? title,
    List<String>? labels,
  }) async {
    final body = <String, dynamic>{'url': url};
    final normalizedTitle = title?.trim();
    if (normalizedTitle != null && normalizedTitle.isNotEmpty) {
      body['title'] = normalizedTitle;
    }
    if (labels != null && labels.isNotEmpty) {
      body['labels'] = labels;
    }

    final response = await _client.post(
      _uri('/bookmarks'),
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );

    if (response.statusCode != 202 && response.statusCode != 200) {
      throw ReadeckApiException(response.statusCode, response.body);
    }

    final bookmarkId = response.headers['bookmark-id'];
    if (bookmarkId == null || bookmarkId.isEmpty) {
      throw ReadeckApiException(
        response.statusCode,
        'Server response is missing the bookmark-id header.',
      );
    }

    return BookmarkCreateResponse(bookmarkId: bookmarkId);
  }

  Future<void> updateBookmark(
    String id, {
    String? title,
    bool? isMarked,
    bool? isArchived,
    int? readProgress,
    List<String>? labels,
    List<String>? addLabels,
    List<String>? removeLabels,
  }) async {
    final body = <String, dynamic>{};
    if (title != null) body['title'] = title;
    if (isMarked != null) body['is_marked'] = isMarked;
    if (isArchived != null) body['is_archived'] = isArchived;
    if (readProgress != null) {
      body['read_progress'] = readProgress.clamp(0, 100);
    }
    if (labels != null) body['labels'] = labels;
    if (addLabels != null) body['add_labels'] = addLabels;
    if (removeLabels != null) body['remove_labels'] = removeLabels;
    if (body.isEmpty) return;

    final response = await _client.patch(
      _uri('/bookmarks/${Uri.encodeComponent(id)}'),
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );
    if (response.statusCode != 200 && response.statusCode != 204) {
      throw ReadeckApiException(response.statusCode, response.body);
    }
  }

  Future<void> archiveBookmark(String id) async {
    await updateBookmark(id, isArchived: true);
  }

  Future<void> deleteBookmark(String id) async {
    final response = await _client.delete(
      _uri('/bookmarks/${Uri.encodeComponent(id)}'),
      headers: _headers,
    );
    if (response.statusCode != 204 && response.statusCode != 200) {
      throw ReadeckApiException(response.statusCode, response.body);
    }
  }

  Future<String> getBookmarkArticle(String id) async {
    final response = await _client.get(
      _uri('/bookmarks/${Uri.encodeComponent(id)}/article'),
      headers: {..._headers, 'Accept': 'text/html'},
    );
    if (response.statusCode != 200) {
      throw ReadeckApiException(response.statusCode, response.body);
    }
    return response.body;
  }

  Future<List<LabelInfo>> getLabels() async {
    final response = await _client.get(
      _uri('/bookmarks/labels'),
      headers: _headers,
    );
    if (response.statusCode != 200) {
      throw ReadeckApiException(response.statusCode, response.body);
    }
    final decoded = jsonDecode(response.body) as List<dynamic>;
    return decoded
        .map((item) => LabelInfo.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<List<BookmarkCollection>> getCollections() async {
    final response = await _client.get(
      _uri('/bookmarks/collections'),
      headers: _headers,
    );
    if (response.statusCode != 200) {
      throw ReadeckApiException(response.statusCode, response.body);
    }
    final decoded = jsonDecode(response.body) as List<dynamic>;
    return decoded
        .map(
          (item) => BookmarkCollection.fromJson(item as Map<String, dynamic>),
        )
        .toList();
  }

  Future<BookmarkCollection> createCollection({
    required String name,
    List<String>? labels,
    String? search,
    bool? isMarked,
    bool? isArchived,
  }) async {
    final body = <String, dynamic>{'name': name.trim()};
    if (labels != null && labels.isNotEmpty) {
      body['labels'] = labels.join(',');
    }
    if (search != null && search.trim().isNotEmpty) {
      body['search'] = search.trim();
    }
    if (isMarked != null) body['is_marked'] = isMarked;
    if (isArchived != null) body['is_archived'] = isArchived;

    final response = await _client.post(
      _uri('/bookmarks/collections'),
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );
    if (response.statusCode != 201 &&
        response.statusCode != 200 &&
        response.statusCode != 202) {
      throw ReadeckApiException(response.statusCode, response.body);
    }
    if (response.body.trim().isEmpty) {
      return BookmarkCollection(id: '', name: name.trim());
    }
    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic> && decoded.containsKey('id')) {
      return BookmarkCollection.fromJson(decoded);
    }
    return BookmarkCollection(id: '', name: name.trim());
  }

  Future<void> deleteCollection(String id) async {
    final response = await _client.delete(
      _uri('/bookmarks/collections/${Uri.encodeComponent(id)}'),
      headers: _headers,
    );
    if (response.statusCode != 204 && response.statusCode != 200) {
      throw ReadeckApiException(response.statusCode, response.body);
    }
  }

  Future<List<BookmarkAnnotation>> getAnnotations(String bookmarkId) async {
    final response = await _client.get(
      _uri('/bookmarks/${Uri.encodeComponent(bookmarkId)}/annotations'),
      headers: _headers,
    );
    if (response.statusCode != 200) {
      throw ReadeckApiException(response.statusCode, response.body);
    }
    final decoded = jsonDecode(response.body) as List<dynamic>;
    return decoded
        .map(
          (item) => BookmarkAnnotation.fromJson(
            item as Map<String, dynamic>,
            fallbackBookmarkId: bookmarkId,
          ),
        )
        .toList();
  }

  Future<List<BookmarkAnnotation>> getAllAnnotations({
    String? search,
    String? color,
    int limit = 100,
    int offset = 0,
  }) async {
    final params = <String, String>{
      'limit': limit.toString(),
      'offset': offset.toString(),
    };
    if (search != null && search.trim().isNotEmpty) {
      params['search'] = search.trim();
    }
    if (color != null && color.trim().isNotEmpty) {
      params['color'] = color.trim();
    }
    final response = await _client.get(
      _uri('/bookmarks/annotations', params),
      headers: _headers,
    );
    if (response.statusCode != 200) {
      throw ReadeckApiException(response.statusCode, response.body);
    }
    final decoded = jsonDecode(response.body) as List<dynamic>;
    return decoded
        .map(
          (item) => BookmarkAnnotation.fromJson(item as Map<String, dynamic>),
        )
        .toList();
  }

  Future<BookmarkAnnotation> createAnnotation(
    String bookmarkId, {
    required String text,
    String color = 'yellow',
    String note = '',
    String startSelector = 'p:nth-of-type(1)',
    String endSelector = 'p:nth-of-type(1)',
    int startOffset = 0,
    int? endOffset,
  }) async {
    final payload = <String, dynamic>{
      'color': color,
      'start_selector': startSelector,
      'end_selector': endSelector,
      'start_offset': startOffset,
      'end_offset': endOffset ?? text.length,
      'text': text,
      if (note.trim().isNotEmpty) 'note': note.trim(),
    };
    final response = await _client.post(
      _uri('/bookmarks/${Uri.encodeComponent(bookmarkId)}/annotations'),
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode(payload),
    );
    if (response.statusCode != 201 && response.statusCode != 200) {
      throw ReadeckApiException(response.statusCode, response.body);
    }
    return BookmarkAnnotation.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
      fallbackBookmarkId: bookmarkId,
    );
  }

  Future<void> updateAnnotation(
    String bookmarkId,
    String annotationId, {
    String? color,
    String? note,
  }) async {
    final payload = <String, dynamic>{};
    if (color != null) payload['color'] = color;
    if (note != null) payload['note'] = note;
    if (payload.isEmpty) return;

    final response = await _client.patch(
      _uri(
        '/bookmarks/${Uri.encodeComponent(bookmarkId)}/annotations/${Uri.encodeComponent(annotationId)}',
      ),
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode(payload),
    );
    if (response.statusCode != 200 && response.statusCode != 204) {
      throw ReadeckApiException(response.statusCode, response.body);
    }
  }

  Future<void> deleteAnnotation(String bookmarkId, String annotationId) async {
    final response = await _client.delete(
      _uri(
        '/bookmarks/${Uri.encodeComponent(bookmarkId)}/annotations/${Uri.encodeComponent(annotationId)}',
      ),
      headers: _headers,
    );
    if (response.statusCode != 204 && response.statusCode != 200) {
      throw ReadeckApiException(response.statusCode, response.body);
    }
  }

  void dispose() {
    _client.close();
  }
}
