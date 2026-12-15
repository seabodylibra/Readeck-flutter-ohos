// SPDX-License-Identifier: GPL-3.0-or-later

class BookmarkCollection {
  final String id;
  final String name;
  final String href;
  final int bookmarkCount;
  final List<String> labels;
  final String? search;
  final bool? isMarked;
  final bool? isArchived;

  const BookmarkCollection({
    required this.id,
    required this.name,
    this.href = '',
    this.bookmarkCount = 0,
    this.labels = const [],
    this.search,
    this.isMarked,
    this.isArchived,
  });

  factory BookmarkCollection.fromJson(Map<String, dynamic> json) {
    final labelsRaw = json['labels'];
    final List<String> labels;
    if (labelsRaw is List) {
      labels = labelsRaw.map((e) => e.toString()).toList(growable: false);
    } else if (labelsRaw is String && labelsRaw.trim().isNotEmpty) {
      labels = labelsRaw
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(growable: false);
    } else {
      labels = const <String>[];
    }
    return BookmarkCollection(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      href: (json['href'] ?? '').toString(),
      bookmarkCount:
          (json['count'] as num?)?.toInt() ??
          (json['bookmark_count'] as num?)?.toInt() ??
          0,
      labels: labels,
      search: json['search'] as String?,
      isMarked: json['is_marked'] as bool?,
      isArchived: json['is_archived'] as bool?,
    );
  }
}
