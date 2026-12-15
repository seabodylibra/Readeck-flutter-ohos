// SPDX-License-Identifier: GPL-3.0-or-later

class BookmarkAnnotation {
  final String id;
  final String bookmarkId;
  final String bookmarkTitle;
  final String text;
  final String color;
  final String note;
  final String startSelector;
  final String endSelector;
  final int startOffset;
  final int endOffset;
  final DateTime created;

  const BookmarkAnnotation({
    required this.id,
    required this.bookmarkId,
    this.bookmarkTitle = '',
    required this.text,
    this.color = 'yellow',
    this.note = '',
    this.startSelector = '',
    this.endSelector = '',
    this.startOffset = 0,
    this.endOffset = 0,
    required this.created,
  });

  factory BookmarkAnnotation.fromJson(
    Map<String, dynamic> json, {
    String? fallbackBookmarkId,
  }) {
    final createdRaw = json['created'] as String?;
    return BookmarkAnnotation(
      id: (json['id'] ?? '').toString(),
      bookmarkId:
          (json['bookmark_id'] ?? fallbackBookmarkId ?? '').toString(),
      bookmarkTitle: (json['bookmark_title'] ?? '').toString(),
      text: (json['text'] ?? '').toString(),
      color: (json['color'] ?? 'yellow').toString(),
      note: (json['note'] ?? '').toString(),
      startSelector: (json['start_selector'] ?? '').toString(),
      endSelector: (json['end_selector'] ?? '').toString(),
      startOffset: (json['start_offset'] as num?)?.toInt() ?? 0,
      endOffset: (json['end_offset'] as num?)?.toInt() ?? 0,
      created: createdRaw != null
          ? (DateTime.tryParse(createdRaw) ?? DateTime.now().toUtc())
          : DateTime.now().toUtc(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'bookmark_id': bookmarkId,
    'bookmark_title': bookmarkTitle,
    'text': text,
    'color': color,
    'note': note,
    'start_selector': startSelector,
    'end_selector': endSelector,
    'start_offset': startOffset,
    'end_offset': endOffset,
    'created': created.toUtc().toIso8601String(),
  };

  BookmarkAnnotation copyWith({
    String? color,
    String? note,
    String? text,
  }) {
    return BookmarkAnnotation(
      id: id,
      bookmarkId: bookmarkId,
      bookmarkTitle: bookmarkTitle,
      text: text ?? this.text,
      color: color ?? this.color,
      note: note ?? this.note,
      startSelector: startSelector,
      endSelector: endSelector,
      startOffset: startOffset,
      endOffset: endOffset,
      created: created,
    );
  }
}
