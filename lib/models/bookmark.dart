// SPDX-License-Identifier: GPL-3.0-or-later

class Bookmark {
  final String id;
  final String title;
  final String url;
  final String siteName;
  final String description;
  final int readingTime;
  final int readProgress;
  final bool isMarked;
  final bool isArchived;
  final List<String> labels;
  final String? thumbnailSrc;
  final DateTime created;
  final DateTime? published;
  final String type;
  final List<String> authors;
  final int wordCount;

  const Bookmark({
    required this.id,
    required this.title,
    required this.url,
    required this.siteName,
    required this.description,
    required this.readingTime,
    required this.readProgress,
    required this.isMarked,
    required this.isArchived,
    required this.labels,
    required this.thumbnailSrc,
    required this.created,
    required this.published,
    this.type = 'article',
    this.authors = const [],
    this.wordCount = 0,
  });

  factory Bookmark.fromJson(Map<String, dynamic> json) {
    String? thumbnail;
    final resources = json['resources'] as Map<String, dynamic>?;
    if (resources != null) {
      final thumb = resources['thumbnail'] as Map<String, dynamic>?;
      if (thumb != null && thumb['src'] != null) {
        thumbnail = thumb['src'] as String;
      } else {
        final image = resources['image'] as Map<String, dynamic>?;
        if (image != null && image['src'] != null) {
          thumbnail = image['src'] as String;
        }
      }
    }

    return Bookmark(
      id: json['id'] as String,
      title: json['title'] as String? ?? '',
      url: json['url'] as String? ?? '',
      siteName: json['site_name'] as String? ?? '',
      description: json['description'] as String? ?? '',
      readingTime: (json['reading_time'] as num?)?.toInt() ?? 0,
      readProgress: (json['read_progress'] as num?)?.toInt() ?? 0,
      isMarked: json['is_marked'] as bool? ?? false,
      isArchived: json['is_archived'] as bool? ?? false,
      labels:
          (json['labels'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      thumbnailSrc: thumbnail,
      created: DateTime.parse(json['created'] as String),
      published: json['published'] != null
          ? DateTime.tryParse(json['published'] as String)
          : null,
      type: json['type'] as String? ?? 'article',
      authors:
          (json['authors'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      wordCount: (json['word_count'] as num?)?.toInt() ?? 0,
    );
  }

  Bookmark copyWith({
    String? title,
    String? url,
    String? siteName,
    String? description,
    int? readingTime,
    int? readProgress,
    bool? isMarked,
    bool? isArchived,
    List<String>? labels,
    String? thumbnailSrc,
    String? type,
    List<String>? authors,
    int? wordCount,
  }) {
    return Bookmark(
      id: id,
      title: title ?? this.title,
      url: url ?? this.url,
      siteName: siteName ?? this.siteName,
      description: description ?? this.description,
      readingTime: readingTime ?? this.readingTime,
      readProgress: readProgress ?? this.readProgress,
      isMarked: isMarked ?? this.isMarked,
      isArchived: isArchived ?? this.isArchived,
      labels: labels ?? this.labels,
      thumbnailSrc: thumbnailSrc ?? this.thumbnailSrc,
      created: created,
      published: published,
      type: type ?? this.type,
      authors: authors ?? this.authors,
      wordCount: wordCount ?? this.wordCount,
    );
  }
}
