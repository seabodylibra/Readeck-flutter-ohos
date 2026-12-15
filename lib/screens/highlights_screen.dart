// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import '../models/annotation.dart';
import '../services/article_cache_database.dart';
import '../services/readeck_api.dart';

Color annotationAccentColor(String colorName) {
  switch (colorName.toLowerCase()) {
    case 'blue':
      return Colors.blue.shade400;
    case 'green':
      return Colors.green.shade500;
    case 'red':
      return Colors.red.shade400;
    case 'yellow':
    default:
      return Colors.amber.shade600;
  }
}

String annotationColorLabel(AppStrings s, String colorName) {
  switch (colorName.toLowerCase()) {
    case 'blue':
      return s.t('蓝色', 'Blue');
    case 'green':
      return s.t('绿色', 'Green');
    case 'red':
      return s.t('红色', 'Red');
    case 'yellow':
    default:
      return s.t('黄色', 'Yellow');
  }
}

class HighlightsScreen extends StatefulWidget {
  final ReadeckApi api;
  final void Function(String bookmarkId)? onOpenBookmarkId;

  const HighlightsScreen({
    super.key,
    required this.api,
    this.onOpenBookmarkId,
  });

  @override
  State<HighlightsScreen> createState() => _HighlightsScreenState();
}

class _HighlightsScreenState extends State<HighlightsScreen> {
  final _cacheDb = ArticleCacheDatabase();
  final _searchController = TextEditingController();
  List<BookmarkAnnotation> _items = const [];
  bool _loading = true;
  bool _offline = false;
  String? _selectedColor;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _cacheDb.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final query = _searchController.text.trim();
    try {
      final remote = await widget.api.getAllAnnotations(
        search: query.isEmpty ? null : query,
        color: _selectedColor,
      );
      if (!mounted) return;
      setState(() {
        _items = remote;
        _offline = false;
        _loading = false;
      });
    } catch (_) {
      try {
        var cached = await _cacheDb.fetchAllCachedAnnotations();
        if (_selectedColor != null) {
          cached = cached
              .where((a) => a.color.toLowerCase() == _selectedColor)
              .toList();
        }
        if (query.isNotEmpty) {
          final lower = query.toLowerCase();
          cached = cached
              .where(
                (a) =>
                    a.text.toLowerCase().contains(lower) ||
                    a.note.toLowerCase().contains(lower) ||
                    a.bookmarkTitle.toLowerCase().contains(lower),
              )
              .toList();
        }
        if (!mounted) return;
        setState(() {
          _items = cached;
          _offline = true;
          _loading = false;
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _error = '$e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _deleteAnnotation(BookmarkAnnotation item) async {
    final s = AppStrings.of(context);
    try {
      await widget.api.deleteAnnotation(item.bookmarkId, item.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.highlightDeleted)),
      );
      await _load();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.t('删除高亮失败。', 'Failed to delete highlight.')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(s.highlights),
        actions: [
          IconButton(
            tooltip: s.refresh,
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: s.searchHint,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          _load();
                        },
                      )
                    : null,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              onSubmitted: (_) => _load(),
              onChanged: (_) => setState(() {}),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                FilterChip(
                  label: Text(s.allColors),
                  selected: _selectedColor == null,
                  onSelected: (_) {
                    setState(() => _selectedColor = null);
                    _load();
                  },
                ),
                const SizedBox(width: 8),
                for (final c in const ['yellow', 'blue', 'green', 'red']) ...[
                  FilterChip(
                    avatar: CircleAvatar(
                      radius: 6,
                      backgroundColor: annotationAccentColor(c),
                    ),
                    label: Text(annotationColorLabel(s, c)),
                    selected: _selectedColor == c,
                    onSelected: (_) {
                      setState(
                        () => _selectedColor = _selectedColor == c ? null : c,
                      );
                      _load();
                    },
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          if (_offline)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 8),
              color: theme.colorScheme.secondaryContainer,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                s.offlineModeBanner,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSecondaryContainer,
                ),
              ),
            ),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(child: Text(_error!))
                : _items.isEmpty
                ? Center(child: Text(s.noHighlights))
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.separated(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        16,
                        16,
                        24 + MediaQuery.paddingOf(context).bottom,
                      ),
                      itemCount: _items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final item = _items[index];
                        final accent = annotationAccentColor(item.color);
                        return Card(
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap:
                                widget.onOpenBookmarkId != null &&
                                    item.bookmarkId.isNotEmpty
                                ? () {
                                    Navigator.of(context).pop();
                                    widget.onOpenBookmarkId!(item.bookmarkId);
                                  }
                                : null,
                            child: Container(
                              decoration: BoxDecoration(
                                border: Border(
                                  left: BorderSide(color: accent, width: 4),
                                ),
                              ),
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (item.bookmarkTitle.isNotEmpty) ...[
                                    Text(
                                      item.bookmarkTitle,
                                      style: theme.textTheme.labelMedium
                                          ?.copyWith(
                                            color: theme.colorScheme.primary,
                                          ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 6),
                                  ],
                                  Text(
                                    item.text,
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                  if (item.note.trim().isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: theme
                                            .colorScheme
                                            .surfaceContainerHighest,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        item.note,
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 8),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      if (!_offline)
                                        IconButton(
                                          tooltip: s.delete,
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () =>
                                              _deleteAnnotation(item),
                                          icon: const Icon(
                                            Icons.delete_outline,
                                            size: 18,
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
