// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../models/bookmark.dart';

class PendingBookmarkAdd {
  final int id;
  final String url;
  final String? title;
  final List<String> labels;
  final DateTime createdAt;

  const PendingBookmarkAdd({
    required this.id,
    required this.url,
    required this.title,
    required this.labels,
    required this.createdAt,
  });
}

class BookmarkCacheDatabase {
  Database? _db;

  Future<void> init() async {
    if (_db != null) return;

    final supportDir = await getApplicationSupportDirectory();
    final dbPath = '${supportDir.path}/bookmark_cache.db';

    if (!Directory(supportDir.path).existsSync()) {
      Directory(supportDir.path).createSync(recursive: true);
    }

    final db = sqlite3.open(dbPath);
    db.execute('''
      CREATE TABLE IF NOT EXISTS bookmark_cache (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        url TEXT NOT NULL,
        site_name TEXT NOT NULL,
        description TEXT NOT NULL,
        reading_time INTEGER NOT NULL,
        read_progress INTEGER NOT NULL,
        is_marked INTEGER NOT NULL,
        is_archived INTEGER NOT NULL,
        labels_json TEXT NOT NULL,
        thumbnail_src TEXT,
        created TEXT NOT NULL,
        published TEXT
      );
    ''');
    db.execute(
      'CREATE INDEX IF NOT EXISTS idx_bookmark_cache_archived_created ON bookmark_cache(is_archived, created DESC);',
    );
    db.execute('''
      CREATE TABLE IF NOT EXISTS pending_bookmark_adds (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        url TEXT NOT NULL,
        title TEXT,
        labels_json TEXT NOT NULL,
        created_at TEXT NOT NULL
      );
    ''');

    _db = db;
  }

  Future<List<Bookmark>> fetchTopBookmarks({
    required bool archived,
    int limit = 30,
  }) async {
    final db = await _database;
    final rs = db.select(
      '''
      SELECT *
      FROM bookmark_cache
      WHERE is_archived = ?
      ORDER BY created DESC
      LIMIT ?
      ''',
      [archived ? 1 : 0, limit],
    );

    return rs.map(_rowToBookmark).toList(growable: false);
  }

  Future<List<Bookmark>> fetchFilteredBookmarks({
    bool? archived,
    bool? marked,
    String? search,
    String? label,
    int limit = 100,
  }) async {
    final db = await _database;
    final where = <String>[];
    final args = <Object?>[];
    if (archived != null) {
      where.add('is_archived = ?');
      args.add(archived ? 1 : 0);
    }
    if (marked != null) {
      where.add('is_marked = ?');
      args.add(marked ? 1 : 0);
    }
    if (search != null && search.trim().isNotEmpty) {
      final like = '%${search.trim().toLowerCase()}%';
      where.add(
        '(LOWER(title) LIKE ? OR LOWER(description) LIKE ? OR LOWER(site_name) LIKE ? OR LOWER(labels_json) LIKE ?)',
      );
      args.addAll([like, like, like, like]);
    }
    final whereClause = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
    args.add(limit);

    final rs = db.select(
      '''
      SELECT *
      FROM bookmark_cache
      $whereClause
      ORDER BY created DESC
      LIMIT ?
      ''',
      args,
    );
    var results = rs.map(_rowToBookmark).toList();
    if (label != null && label.trim().isNotEmpty) {
      final target = label.trim().toLowerCase();
      results = results
          .where((b) => b.labels.any((l) => l.toLowerCase() == target))
          .toList();
    }
    return results;
  }

  Future<void> replaceTopBookmarks({
    required bool archived,
    required List<Bookmark> bookmarks,
    int limit = 30,
  }) async {
    final db = await _database;
    final capped = bookmarks.take(limit).toList(growable: false);

    db.execute('BEGIN TRANSACTION;');
    try {
      db.execute('DELETE FROM bookmark_cache WHERE is_archived = ?;', [
        archived ? 1 : 0,
      ]);
      for (final bookmark in capped) {
        _insertBookmark(db, bookmark);
      }
      db.execute('COMMIT;');
    } catch (_) {
      db.execute('ROLLBACK;');
      rethrow;
    }
  }

  Future<void> upsertBookmarks(List<Bookmark> bookmarks) async {
    if (bookmarks.isEmpty) return;
    final db = await _database;
    db.execute('BEGIN TRANSACTION;');
    try {
      for (final bookmark in bookmarks) {
        _insertBookmark(db, bookmark);
      }
      db.execute('COMMIT;');
    } catch (_) {
      db.execute('ROLLBACK;');
      rethrow;
    }
  }

  Future<void> updateBookmarkLocal(
    String id, {
    String? title,
    bool? isMarked,
    bool? isArchived,
    int? readProgress,
    List<String>? labels,
  }) async {
    final db = await _database;
    final sets = <String>[];
    final args = <Object?>[];
    if (title != null) {
      sets.add('title = ?');
      args.add(title);
    }
    if (isMarked != null) {
      sets.add('is_marked = ?');
      args.add(isMarked ? 1 : 0);
    }
    if (isArchived != null) {
      sets.add('is_archived = ?');
      args.add(isArchived ? 1 : 0);
    }
    if (readProgress != null) {
      sets.add('read_progress = ?');
      args.add(readProgress.clamp(0, 100));
    }
    if (labels != null) {
      sets.add('labels_json = ?');
      args.add(jsonEncode(labels));
    }
    if (sets.isEmpty) return;
    args.add(id);
    db.execute(
      'UPDATE bookmark_cache SET ${sets.join(', ')} WHERE id = ?;',
      args,
    );
  }

  Future<void> archiveBookmark(String id) async {
    final db = await _database;
    db.execute('UPDATE bookmark_cache SET is_archived = 1 WHERE id = ?;', [id]);
    await _trimBucket(archived: true);
  }

  Future<void> deleteBookmark(String id) async {
    final db = await _database;
    db.execute('DELETE FROM bookmark_cache WHERE id = ?;', [id]);
  }

  // Offline queued bookmark adds
  Future<void> queuePendingBookmark({
    required String url,
    String? title,
    List<String> labels = const [],
  }) async {
    final db = await _database;
    db.execute(
      '''
      INSERT INTO pending_bookmark_adds (url, title, labels_json, created_at)
      VALUES (?, ?, ?, ?);
      ''',
      [
        url.trim(),
        title?.trim(),
        jsonEncode(labels),
        DateTime.now().toUtc().toIso8601String(),
      ],
    );
  }

  Future<List<PendingBookmarkAdd>> listPendingBookmarks() async {
    final db = await _database;
    final rs = db.select(
      'SELECT * FROM pending_bookmark_adds ORDER BY id ASC;',
    );
    return rs
        .map((row) {
          final labelsRaw = jsonDecode(row['labels_json'] as String) as List;
          return PendingBookmarkAdd(
            id: row['id'] as int,
            url: row['url'] as String,
            title: row['title'] as String?,
            labels: labelsRaw.map((e) => e.toString()).toList(growable: false),
            createdAt: DateTime.parse(row['created_at'] as String),
          );
        })
        .toList(growable: false);
  }

  Future<void> removePendingBookmark(int id) async {
    final db = await _database;
    db.execute('DELETE FROM pending_bookmark_adds WHERE id = ?;', [id]);
  }

  Future<void> clearAllData() async {
    final db = await _database;
    db.execute('DELETE FROM bookmark_cache;');
    db.execute('DELETE FROM pending_bookmark_adds;');
  }

  void dispose() {
    _db?.close();
    _db = null;
  }

  Future<Database> get _database async {
    await init();
    return _db!;
  }

  void _insertBookmark(Database db, Bookmark bookmark) {
    db.execute(
      '''
      INSERT INTO bookmark_cache (
        id,
        title,
        url,
        site_name,
        description,
        reading_time,
        read_progress,
        is_marked,
        is_archived,
        labels_json,
        thumbnail_src,
        created,
        published
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        title = excluded.title,
        url = excluded.url,
        site_name = excluded.site_name,
        description = excluded.description,
        reading_time = excluded.reading_time,
        read_progress = excluded.read_progress,
        is_marked = excluded.is_marked,
        is_archived = excluded.is_archived,
        labels_json = excluded.labels_json,
        thumbnail_src = excluded.thumbnail_src,
        created = excluded.created,
        published = excluded.published
      ;
      ''',
      [
        bookmark.id,
        bookmark.title,
        bookmark.url,
        bookmark.siteName,
        bookmark.description,
        bookmark.readingTime,
        bookmark.readProgress,
        bookmark.isMarked ? 1 : 0,
        bookmark.isArchived ? 1 : 0,
        jsonEncode(bookmark.labels),
        bookmark.thumbnailSrc,
        bookmark.created.toIso8601String(),
        bookmark.published?.toIso8601String(),
      ],
    );
  }

  Bookmark _rowToBookmark(Row row) {
    final labelsRaw = row['labels_json'] as String;
    final labelsDecoded = jsonDecode(labelsRaw) as List<dynamic>;

    return Bookmark(
      id: row['id'] as String,
      title: row['title'] as String,
      url: row['url'] as String,
      siteName: row['site_name'] as String,
      description: row['description'] as String,
      readingTime: row['reading_time'] as int,
      readProgress: row['read_progress'] as int,
      isMarked: (row['is_marked'] as int) == 1,
      isArchived: (row['is_archived'] as int) == 1,
      labels: labelsDecoded.map((e) => e as String).toList(growable: false),
      thumbnailSrc: row['thumbnail_src'] as String?,
      created: DateTime.parse(row['created'] as String),
      published: row['published'] != null
          ? DateTime.tryParse(row['published'] as String)
          : null,
    );
  }

  Future<void> _trimBucket({required bool archived, int limit = 60}) async {
    final db = await _database;
    final rs = db.select(
      '''
      SELECT id
      FROM bookmark_cache
      WHERE is_archived = ?
      ORDER BY created DESC
      ''',
      [archived ? 1 : 0],
    );

    if (rs.length <= limit) {
      return;
    }

    for (final row in rs.skip(limit)) {
      db.execute('DELETE FROM bookmark_cache WHERE id = ?;', [row['id']]);
    }
  }
}
