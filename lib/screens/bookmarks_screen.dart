// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../l10n/app_strings.dart';
import '../models/auth_session.dart';
import '../models/bookmark.dart';
import '../models/collection.dart';
import '../ohos/ohos_bridge.dart';
import '../repositories/bookmark_repository.dart';
import '../services/article_cache_database.dart';
import '../services/article_image_cache.dart';
import '../services/bookmark_cache_database.dart';
import '../services/preferences_controller.dart';
import '../services/readeck_api.dart';
import 'article_screen.dart';
import 'highlights_screen.dart';
import 'settings_screen.dart';

enum _BookmarkFilter { unread, favorites, archived, all }

class BookmarksScreen extends StatefulWidget {
  final AuthSession session;
  final PreferencesController? preferencesController;
  final Future<void> Function() onSignedOut;
  final Future<void> Function() onSessionExpired;

  const BookmarksScreen({
    super.key,
    required this.session,
    this.preferencesController,
    required this.onSignedOut,
    required this.onSessionExpired,
  });

  @override
  State<BookmarksScreen> createState() => _BookmarksScreenState();
}

class _BookmarksScreenState extends State<BookmarksScreen>
    with WidgetsBindingObserver {
  late final ReadeckApi _api;
  late final BookmarkCacheDatabase _cacheDb;
  late final BookmarkRepository _repository;
  final TextEditingController _searchController = TextEditingController();

  final List<Bookmark> _bookmarks = [];
  List<LabelInfo> _labels = const [];
  List<BookmarkCollection> _collections = const [];
  List<PendingBookmarkAdd> _pendingAdds = const [];

  _BookmarkFilter _filter = _BookmarkFilter.unread;
  String? _selectedLabel;
  BookmarkCollection? _selectedCollection;
  String _sort = '-created';
  bool _searchVisible = false;
  int _totalCount = 0;
  bool _loading = true;
  bool _loadingMore = false;
  bool _showingCachedData = false;
  String? _error;
  int _loadVersion = 0;
  Bookmark? _selectedBookmark;
  StreamSubscription<String>? _shareSubscription;

  static const _pageSize = 30;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _api = ReadeckApi.fromSession(widget.session);
    _cacheDb = BookmarkCacheDatabase();
    _repository = BookmarkRepository(
      api: _api,
      cacheDb: _cacheDb,
      articleCacheDb: ArticleCacheDatabase(),
    );
    _loadBookmarks();
    _loadSidebarMetadata();
    _initIncomingShares();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_drainPendingQueue(silent: true));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _shareSubscription?.cancel();
    _searchController.dispose();
    _repository.dispose();
    _api.dispose();
    super.dispose();
  }

  Future<void> _initIncomingShares() async {
    _shareSubscription = OhosShareBridge.instance.incomingShares.listen(
      (raw) => _handleIncomingShare(raw),
    );
    final initial = await OhosShareBridge.instance.getInitialSharedText();
    if (initial != null && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _handleIncomingShare(initial);
      });
    }
  }

  void _handleIncomingShare(String raw) {
    final url = OhosShareBridge.extractFirstHttpUrl(raw);
    if (url == null) return;
    final titleHint = OhosShareBridge.extractTitleHint(raw, url);
    _showAddBookmarkDialog(initialUrl: url, initialTitle: titleHint);
  }

  Future<void> _loadSidebarMetadata() async {
    try {
      final pending = await _cacheDb.listPendingBookmarks();
      if (mounted) setState(() => _pendingAdds = pending);
    } catch (_) {}

    try {
      final labels = await _api.getLabels();
      final collections = await _api.getCollections();
      if (!mounted) return;
      setState(() {
        _labels = labels;
        _collections = collections;
      });
    } catch (_) {
      // Offline or older server without labels/collections endpoint.
    }
  }

  bool get _hasActiveQueryFilters =>
      _searchController.text.trim().isNotEmpty ||
      _selectedLabel != null ||
      _selectedCollection != null ||
      _filter == _BookmarkFilter.favorites ||
      _filter == _BookmarkFilter.all ||
      _sort != '-created';

  bool? get _archivedParam {
    switch (_filter) {
      case _BookmarkFilter.unread:
        return false;
      case _BookmarkFilter.archived:
        return true;
      case _BookmarkFilter.favorites:
      case _BookmarkFilter.all:
        return null;
    }
  }

  bool? get _markedParam => _filter == _BookmarkFilter.favorites ? true : null;

  Future<void> _loadBookmarks() async {
    final currentLoad = ++_loadVersion;
    setState(() {
      _loading = true;
      _error = null;
      _showingCachedData = false;
    });

    await _drainPendingQueue(silent: true);

    try {
      if (!_hasActiveQueryFilters) {
        await _repository
            .streamFirstPage(
              archived: _filter == _BookmarkFilter.archived,
              limit: _pageSize,
            )
            .listen((value) {
              if (!mounted || currentLoad != _loadVersion) return;
              setState(() {
                _bookmarks
                  ..clear()
                  ..addAll(value.bookmarks);
                _totalCount = value.totalCount;
                _showingCachedData = value.isOffline;
                _loading = false;
                _error = null;
              });
            })
            .asFuture<void>();
      } else {
        try {
          final response = await _api.getBookmarks(
            limit: _pageSize,
            offset: 0,
            archived: _archivedParam,
            isMarked: _markedParam,
            search: _searchController.text.trim().isEmpty
                ? null
                : _searchController.text.trim(),
            labels: _selectedLabel != null ? [_selectedLabel!] : null,
            collectionId: _selectedCollection?.id,
            sort: _sort,
          );
          await _cacheDb.upsertBookmarks(response.bookmarks);
          if (!mounted || currentLoad != _loadVersion) return;
          setState(() {
            _bookmarks
              ..clear()
              ..addAll(response.bookmarks);
            _totalCount = response.totalCount;
            _showingCachedData = false;
            _loading = false;
          });
        } catch (err) {
          if (await _handleAuthError(err)) return;
          final cached = await _cacheDb.fetchFilteredBookmarks(
            archived: _archivedParam,
            marked: _markedParam,
            search: _searchController.text.trim(),
            label: _selectedLabel,
          );
          if (!mounted || currentLoad != _loadVersion) return;
          setState(() {
            _bookmarks
              ..clear()
              ..addAll(cached);
            _totalCount = cached.length;
            _showingCachedData = true;
            _loading = false;
          });
        }
      }
    } catch (e) {
      if (await _handleAuthError(e)) return;
      if (!mounted || currentLoad != _loadVersion) return;
      setState(() => _error = AppStrings.of(context).loadBookmarksFailed);
    } finally {
      if (mounted && currentLoad == _loadVersion) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore ||
        _showingCachedData ||
        _bookmarks.length >= _totalCount) {
      return;
    }

    setState(() => _loadingMore = true);
    try {
      final response = await _api.getBookmarks(
        limit: _pageSize,
        offset: _bookmarks.length,
        archived: _archivedParam,
        isMarked: _markedParam,
        search: _searchController.text.trim().isEmpty
            ? null
            : _searchController.text.trim(),
        labels: _selectedLabel != null ? [_selectedLabel!] : null,
        collectionId: _selectedCollection?.id,
        sort: _sort,
      );
      if (!mounted) return;
      setState(() {
        _bookmarks.addAll(response.bookmarks);
        _totalCount = response.totalCount;
      });
    } catch (error) {
      await _handleAuthError(error);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _drainPendingQueue({bool silent = false}) async {
    try {
      final pending = await _cacheDb.listPendingBookmarks();
      if (pending.isEmpty) {
        if (mounted && _pendingAdds.isNotEmpty) {
          setState(() => _pendingAdds = const []);
        }
        return;
      }
      var synced = 0;
      for (final item in pending) {
        try {
          await _api.createBookmark(
            url: item.url,
            title: item.title,
            labels: item.labels.isEmpty ? null : item.labels,
          );
          await _cacheDb.removePendingBookmark(item.id);
          synced++;
        } catch (_) {
          break;
        }
      }
      final remaining = await _cacheDb.listPendingBookmarks();
      if (!mounted) return;
      setState(() => _pendingAdds = remaining);
      if (!silent && synced > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              AppStrings.of(context).t(
                '已同步 $synced 条离线待添加书签。',
                'Synced $synced queued offline bookmark(s).',
              ),
            ),
          ),
        );
        await _loadBookmarks();
      }
    } catch (_) {}
  }

  void _selectFilter(_BookmarkFilter filter) {
    setState(() {
      _filter = filter;
      _selectedCollection = null;
      _bookmarks.clear();
      _totalCount = 0;
    });
    _loadBookmarks();
  }

  Future<void> _showAddBookmarkDialog({
    String? initialUrl,
    String? initialTitle,
  }) async {
    final s = AppStrings.of(context);
    var urlInput = initialUrl ?? '';
    var titleInput = initialTitle ?? '';
    var labelsInput = '';
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.addBookmark),
        content: SizedBox(
          width: 420,
          child: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    initialValue: urlInput,
                    onChanged: (value) => urlInput = value,
                    keyboardType: TextInputType.url,
                    autofocus: initialUrl == null,
                    decoration: InputDecoration(
                      labelText: s.bookmarkUrl,
                      hintText: 'https://...',
                      border: const OutlineInputBorder(),
                    ),
                    validator: (v) {
                      final uri = Uri.tryParse((v ?? '').trim());
                      if (uri == null ||
                          !uri.hasScheme ||
                          uri.host.isEmpty ||
                          (uri.scheme != 'http' && uri.scheme != 'https')) {
                        return s.enterValidUrl;
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    initialValue: titleInput,
                    onChanged: (value) => titleInput = value,
                    decoration: InputDecoration(
                      labelText: s.bookmarkTitleOptional,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    initialValue: labelsInput,
                    onChanged: (value) => labelsInput = value,
                    decoration: InputDecoration(
                      labelText: s.bookmarkLabelsOptional,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(ctx).pop(true);
              }
            },
            child: Text(s.save),
          ),
        ],
      ),
    );

    final url = urlInput.trim();
    final title = titleInput.trim();
    final labels = labelsInput
        .split(RegExp(r'[,，]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    if (confirmed != true || !mounted) return;
    try {
      await _api.createBookmark(
        url: url,
        title: title.isEmpty ? null : title,
        labels: labels.isEmpty ? null : labels,
      );
    } catch (err) {
      if (await _handleAuthError(err)) return;
      if (!mounted) return;
      if (err is! http.ClientException && err is! TimeoutException) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.t(
                '无法确认保存结果，请刷新列表后检查。',
                'Could not confirm save. Refresh the list to check.',
              ),
            ),
          ),
        );
        return;
      }
      await _cacheDb.queuePendingBookmark(
        url: url,
        title: title.isEmpty ? null : title,
        labels: labels,
      );
      final pending = await _cacheDb.listPendingBookmarks();
      if (!mounted) return;
      setState(() => _pendingAdds = pending);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(s.bookmarkQueuedOffline)));
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(s.bookmarkSaved)));
    await _loadBookmarks();
    await _loadSidebarMetadata();
  }

  Future<void> _showCollectionsSheet() async {
    final s = AppStrings.of(context);
    await _loadSidebarMetadata();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      s.collections,
                      style: Theme.of(ctx).textTheme.titleMedium,
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _showCreateCollectionDialog();
                    },
                    icon: const Icon(Icons.add),
                    label: Text(s.newCollection),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_collections.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Text(s.noCollections),
                )
              else
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(ctx).size.height * 0.5,
                  ),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _collections.length,
                    itemBuilder: (_, index) {
                      final col = _collections[index];
                      final selected = _selectedCollection?.id == col.id;
                      return ListTile(
                        leading: Icon(
                          selected
                              ? Icons.folder_special
                              : Icons.folder_outlined,
                        ),
                        title: Text(col.name),
                        subtitle: col.labels.isNotEmpty
                            ? Text(col.labels.join(', '))
                            : null,
                        trailing: IconButton(
                          tooltip: s.delete,
                          icon: const Icon(Icons.delete_outline, size: 20),
                          onPressed: () async {
                            Navigator.of(ctx).pop();
                            try {
                              await _api.deleteCollection(col.id);
                              if (_selectedCollection?.id == col.id) {
                                setState(() => _selectedCollection = null);
                              }
                              await _loadSidebarMetadata();
                              await _loadBookmarks();
                            } catch (_) {}
                          },
                        ),
                        onTap: () {
                          Navigator.of(ctx).pop();
                          setState(() {
                            _selectedCollection = selected ? null : col;
                          });
                          _loadBookmarks();
                        },
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showCreateCollectionDialog() async {
    final s = AppStrings.of(context);
    var nameInput = '';
    var labelsInput = _selectedLabel ?? '';
    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.newCollection),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: nameInput,
                onChanged: (value) => nameInput = value,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: s.collectionName,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                initialValue: labelsInput,
                onChanged: (value) => labelsInput = value,
                decoration: InputDecoration(
                  labelText: s.bookmarkLabelsOptional,
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.save),
          ),
        ],
      ),
    );
    final name = nameInput.trim();
    final labels = labelsInput
        .split(RegExp(r'[,，]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    if (created != true || name.isEmpty || !mounted) return;
    try {
      await _api.createCollection(
        name: name,
        labels: labels.isEmpty ? null : labels,
        search: _searchController.text.trim().isEmpty
            ? null
            : _searchController.text.trim(),
        isMarked: _markedParam,
        isArchived: _archivedParam,
      );
      await _loadSidebarMetadata();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.t('创建收藏集失败。', 'Failed to create collection.')),
        ),
      );
    }
  }

  Future<void> _openHighlights() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HighlightsScreen(
          api: _api,
          onOpenBookmarkId: (bookmarkId) async {
            final localMatch = _bookmarks
                .where((b) => b.id == bookmarkId)
                .firstOrNull;
            if (localMatch != null) {
              _openBookmark(localMatch, isWide: _isWideContext(context));
              return;
            }
            try {
              final fetched = await _api.getBookmark(bookmarkId);
              if (mounted) {
                _openBookmark(fetched, isWide: _isWideContext(context));
              }
            } catch (_) {}
          },
        ),
      ),
    );
  }

  Future<void> _logout() async {
    final s = AppStrings.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.signOut),
        content: Text(s.signOutConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.signOut),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _cacheDb.clearAllData();
    await widget.onSignedOut();
  }

  bool _isWideContext(BuildContext context) =>
      MediaQuery.of(context).size.width >= 760;

  void _onBookmarkUpdated(Bookmark updated) {
    final index = _bookmarks.indexWhere((b) => b.id == updated.id);
    if (index != -1) {
      setState(() {
        _bookmarks[index] = updated;
        if (_selectedBookmark?.id == updated.id) {
          _selectedBookmark = updated;
        }
      });
    }
  }

  Future<void> _openBookmark(Bookmark bookmark, {required bool isWide}) async {
    if (isWide) {
      setState(() => _selectedBookmark = bookmark);
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ArticleScreen(
          session: widget.session,
          bookmark: bookmark,
          api: _api,
          preferencesController: widget.preferencesController,
          onBookmarkUpdated: _onBookmarkUpdated,
        ),
      ),
    );
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            SettingsScreen(preferencesController: widget.preferencesController),
      ),
    );
  }

  String _thumbnailUrl(Bookmark bookmark) {
    if (bookmark.thumbnailSrc == null) return '';
    final src = bookmark.thumbnailSrc!;
    if (src.startsWith('http')) return src;
    return '${widget.session.baseUrl}$src';
  }

  Future<bool> _handleAuthError(Object error) async {
    if (error is ReadeckApiException &&
        (error.statusCode == 401 || error.statusCode == 403)) {
      await widget.onSessionExpired();
      return true;
    }
    return false;
  }

  String _currentTitle(AppStrings s) {
    if (_selectedCollection != null) return _selectedCollection!.name;
    switch (_filter) {
      case _BookmarkFilter.unread:
        return s.unread;
      case _BookmarkFilter.favorites:
        return s.favorites;
      case _BookmarkFilter.archived:
        return s.archived;
      case _BookmarkFilter.all:
        return s.allBookmarks;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final hasActiveOverlay =
        _searchVisible || _selectedLabel != null || _selectedCollection != null;
    return PopScope(
      canPop: !hasActiveOverlay,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        setState(() {
          if (_searchVisible) {
            _searchController.clear();
            _searchVisible = false;
          } else if (_selectedLabel != null) {
            _selectedLabel = null;
          } else if (_selectedCollection != null) {
            _selectedCollection = null;
          }
        });
        _loadBookmarks();
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 760;
          return Scaffold(
            appBar: AppBar(
              title: _searchVisible
                  ? TextField(
                      controller: _searchController,
                      autofocus: true,
                      decoration: InputDecoration(
                        hintText: s.searchHint,
                        border: InputBorder.none,
                      ),
                      onSubmitted: (_) => _loadBookmarks(),
                    )
                  : Text(_currentTitle(s)),
              actions: [
                IconButton(
                  tooltip: s.t('搜索', 'Search'),
                  icon: Icon(_searchVisible ? Icons.close : Icons.search),
                  onPressed: () {
                    setState(() {
                      if (_searchVisible) {
                        _searchController.clear();
                        _searchVisible = false;
                        _loadBookmarks();
                      } else {
                        _searchVisible = true;
                      }
                    });
                  },
                ),
                PopupMenuButton<String>(
                  tooltip: s.t('排序', 'Sort'),
                  icon: const Icon(Icons.sort),
                  initialValue: _sort,
                  onSelected: (value) {
                    setState(() => _sort = value);
                    _loadBookmarks();
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(value: '-created', child: Text(s.sortNewest)),
                    PopupMenuItem(value: 'created', child: Text(s.sortOldest)),
                    PopupMenuItem(value: 'title', child: Text(s.sortTitle)),
                    PopupMenuItem(
                      value: '-reading_time',
                      child: Text(s.sortDuration),
                    ),
                  ],
                ),
                IconButton(
                  tooltip: s.collections,
                  icon: const Icon(Icons.folder_outlined),
                  onPressed: _showCollectionsSheet,
                ),
                IconButton(
                  tooltip: s.highlights,
                  icon: const Icon(Icons.border_color_outlined),
                  onPressed: _openHighlights,
                ),
                if (isWide)
                  IconButton(
                    tooltip: s.settings,
                    icon: const Icon(Icons.settings_outlined),
                    onPressed: _openSettings,
                  ),
              ],
            ),
            drawer: isWide ? null : _buildDrawer(s),
            floatingActionButton: isWide
                ? null
                : FloatingActionButton(
                    tooltip: s.addBookmark,
                    onPressed: () => _showAddBookmarkDialog(),
                    child: const Icon(Icons.add_link),
                  ),
            body: SafeArea(
              top: false,
              bottom: false,
              child: isWide
                  ? Row(
                      children: [
                        NavigationRail(
                          selectedIndex: _filter.index,
                          labelType: NavigationRailLabelType.all,
                          onDestinationSelected: (idx) =>
                              _selectFilter(_BookmarkFilter.values[idx]),
                          leading: Padding(
                            padding: const EdgeInsets.only(top: 8, bottom: 12),
                            child: FloatingActionButton.small(
                              heroTag: 'rail_add_bookmark',
                              tooltip: s.addBookmark,
                              onPressed: () => _showAddBookmarkDialog(),
                              child: const Icon(Icons.add_link),
                            ),
                          ),
                          trailing: Expanded(
                            child: Align(
                              alignment: Alignment.bottomCenter,
                              child: Padding(
                                padding: EdgeInsets.only(
                                  bottom:
                                      16 + MediaQuery.paddingOf(context).bottom,
                                ),
                                child: IconButton(
                                  tooltip: s.signOut,
                                  icon: const Icon(Icons.logout),
                                  onPressed: _logout,
                                ),
                              ),
                            ),
                          ),
                          destinations: [
                            NavigationRailDestination(
                              icon: const Icon(Icons.inbox_outlined),
                              selectedIcon: const Icon(Icons.inbox),
                              label: Text(s.unread),
                            ),
                            NavigationRailDestination(
                              icon: const Icon(Icons.star_outline),
                              selectedIcon: const Icon(Icons.star_rounded),
                              label: Text(s.favorites),
                            ),
                            NavigationRailDestination(
                              icon: const Icon(Icons.archive_outlined),
                              selectedIcon: const Icon(Icons.archive),
                              label: Text(s.archived),
                            ),
                            NavigationRailDestination(
                              icon: const Icon(Icons.library_books_outlined),
                              selectedIcon: const Icon(Icons.library_books),
                              label: Text(s.allBookmarks),
                            ),
                          ],
                        ),
                        const VerticalDivider(width: 1),
                        SizedBox(
                          width: constraints.maxWidth >= 1100 ? 400 : 340,
                          child: _buildListPane(s, isWide: true),
                        ),
                        const VerticalDivider(width: 1),
                        Expanded(
                          child: _selectedBookmark == null
                              ? Center(
                                  child: Text(
                                    s.selectArticleHint,
                                    style: Theme.of(context).textTheme.bodyLarge
                                        ?.copyWith(
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.onSurfaceVariant,
                                        ),
                                  ),
                                )
                              : ArticleScreen(
                                  key: ValueKey(_selectedBookmark!.id),
                                  session: widget.session,
                                  bookmark: _selectedBookmark!,
                                  api: _api,
                                  preferencesController:
                                      widget.preferencesController,
                                  onBookmarkUpdated: _onBookmarkUpdated,
                                  embedded: true,
                                ),
                        ),
                      ],
                    )
                  : _buildListPane(s, isWide: false),
            ),
          );
        },
      ),
    );
  }

  Widget _buildDrawer(AppStrings s) {
    return NavigationDrawer(
      selectedIndex: _filter.index,
      onDestinationSelected: (index) {
        Navigator.of(context).pop();
        _selectFilter(_BookmarkFilter.values[index]);
      },
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 16, 16, 10),
          child: Text(
            s.bookmarks,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        NavigationDrawerDestination(
          icon: const Icon(Icons.inbox_outlined),
          selectedIcon: const Icon(Icons.inbox),
          label: Text(s.unread),
        ),
        NavigationDrawerDestination(
          icon: const Icon(Icons.star_outline),
          selectedIcon: const Icon(Icons.star_rounded),
          label: Text(s.favorites),
        ),
        NavigationDrawerDestination(
          icon: const Icon(Icons.archive_outlined),
          selectedIcon: const Icon(Icons.archive),
          label: Text(s.archived),
        ),
        NavigationDrawerDestination(
          icon: const Icon(Icons.library_books_outlined),
          selectedIcon: const Icon(Icons.library_books),
          label: Text(s.allBookmarks),
        ),
        const Divider(indent: 16, endIndent: 16),
        ListTile(
          leading: const Icon(Icons.folder_outlined),
          title: Text(s.collections),
          onTap: () {
            Navigator.of(context).pop();
            _showCollectionsSheet();
          },
        ),
        ListTile(
          leading: const Icon(Icons.border_color_outlined),
          title: Text(s.highlights),
          onTap: () {
            Navigator.of(context).pop();
            _openHighlights();
          },
        ),
        ListTile(
          leading: const Icon(Icons.settings_outlined),
          title: Text(s.settings),
          onTap: () {
            Navigator.of(context).pop();
            _openSettings();
          },
        ),
        ListTile(
          leading: const Icon(Icons.logout),
          title: Text(s.signOut),
          onTap: _logout,
        ),
      ],
    );
  }

  Widget _buildListPane(AppStrings s, {required bool isWide}) {
    final theme = Theme.of(context);
    return Column(
      children: [
        if (_pendingAdds.isNotEmpty)
          Material(
            color: theme.colorScheme.tertiaryContainer,
            child: InkWell(
              onTap: () => _drainPendingQueue(silent: false),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.cloud_upload_outlined,
                      size: 18,
                      color: theme.colorScheme.onTertiaryContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        s.pendingQueueCount(_pendingAdds.length),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onTertiaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (_showingCachedData)
          Container(
            width: double.infinity,
            color: theme.colorScheme.secondaryContainer,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              s.offlineModeBanner,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSecondaryContainer,
              ),
            ),
          ),
        if (_labels.isNotEmpty || _selectedCollection != null)
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              children: [
                if (_selectedCollection != null) ...[
                  InputChip(
                    avatar: const Icon(Icons.folder, size: 16),
                    label: Text(_selectedCollection!.name),
                    onDeleted: () {
                      setState(() => _selectedCollection = null);
                      _loadBookmarks();
                    },
                  ),
                  const SizedBox(width: 6),
                ],
                for (final label in _labels) ...[
                  FilterChip(
                    label: Text('#${label.name}'),
                    selected: _selectedLabel == label.name,
                    onSelected: (_) {
                      setState(() {
                        _selectedLabel = _selectedLabel == label.name
                            ? null
                            : label.name;
                      });
                      _loadBookmarks();
                    },
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
        Expanded(child: _buildListBody(s, isWide: isWide)),
      ],
    );
  }

  Widget _buildListBody(AppStrings s, {required bool isWide}) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              const SizedBox(height: 16),
              FilledButton.tonal(
                onPressed: _loadBookmarks,
                child: Text(s.retry),
              ),
            ],
          ),
        ),
      );
    }
    if (_bookmarks.isEmpty) {
      return RefreshIndicator(
        onRefresh: _loadBookmarks,
        child: ListView(
          children: [
            SizedBox(
              height: 360,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(s.emptyBookmarks, textAlign: TextAlign.center),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () async {
        await _loadBookmarks();
        await _loadSidebarMetadata();
      },
      child: ListView.builder(
        padding: EdgeInsets.only(
          bottom: MediaQuery.paddingOf(context).bottom + (isWide ? 16 : 84),
        ),
        itemCount:
            _bookmarks.length +
            (!_showingCachedData && _bookmarks.length < _totalCount ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == _bookmarks.length) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _loadMore();
            });
            return const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          final bookmark = _bookmarks[index];
          final isSelected = isWide && _selectedBookmark?.id == bookmark.id;
          return Dismissible(
            key: Key('${bookmark.id}_${bookmark.isArchived}'),
            direction: DismissDirection.horizontal,
            background: Container(
              color: Theme.of(context).colorScheme.secondaryContainer,
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Icon(
                    bookmark.isArchived ? Icons.unarchive : Icons.archive,
                    color: Theme.of(context).colorScheme.onSecondaryContainer,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    bookmark.isArchived ? s.unarchive : s.archive,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSecondaryContainer,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
            secondaryBackground: Container(
              color: Theme.of(context).colorScheme.errorContainer,
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    s.delete,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.delete,
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ],
              ),
            ),
            confirmDismiss: (direction) async {
              if (direction == DismissDirection.endToStart) {
                return showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(s.delete),
                    content: Text(s.deleteBookmarkConfirm(bookmark.title)),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(false),
                        child: Text(s.cancel),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.of(ctx).pop(true),
                        child: Text(s.delete),
                      ),
                    ],
                  ),
                );
              }
              return true;
            },
            onDismissed: (direction) async {
              final messenger = ScaffoldMessenger.of(context);
              if (direction == DismissDirection.endToStart) {
                try {
                  await _repository.deleteBookmark(bookmark.id);
                  if (_selectedBookmark?.id == bookmark.id) {
                    setState(() => _selectedBookmark = null);
                  }
                  await _loadBookmarks();
                } catch (error) {
                  if (await _handleAuthError(error)) return;
                  if (!mounted) return;
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(
                        s.t('删除书签失败。', 'Failed to delete bookmark.'),
                      ),
                    ),
                  );
                  await _loadBookmarks();
                }
              } else {
                try {
                  final nextArchived = !bookmark.isArchived;
                  await _api.updateBookmark(
                    bookmark.id,
                    isArchived: nextArchived,
                  );
                  await _cacheDb.updateBookmarkLocal(
                    bookmark.id,
                    isArchived: nextArchived,
                  );
                  await _loadBookmarks();
                } catch (error) {
                  if (await _handleAuthError(error)) return;
                  if (!mounted) return;
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(
                        s.t('更新归档状态失败。', 'Failed to update archive.'),
                      ),
                    ),
                  );
                  await _loadBookmarks();
                }
              }
            },
            child: RepaintBoundary(
              child: _BookmarkTile(
                bookmark: bookmark,
                session: widget.session,
                thumbnailUrl: _thumbnailUrl(bookmark),
                selected: isSelected,
                strings: s,
                onTap: () => _openBookmark(bookmark, isWide: isWide),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _BookmarkTile extends StatelessWidget {
  final Bookmark bookmark;
  final AuthSession session;
  final String thumbnailUrl;
  final bool selected;
  final AppStrings strings;
  final VoidCallback onTap;

  const _BookmarkTile({
    required this.bookmark,
    required this.session,
    required this.thumbnailUrl,
    required this.selected,
    required this.strings,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Material(
      color: selected
          ? theme.colorScheme.secondaryContainer.withValues(alpha: 0.45)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (thumbnailUrl.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: _CachedThumbnail(url: thumbnailUrl, session: session),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bookmark.title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (bookmark.siteName.isNotEmpty) bookmark.siteName,
                        if (bookmark.readingTime > 0)
                          strings.minRead(bookmark.readingTime),
                        if (bookmark.readProgress > 0)
                          strings.readProgressLabel(bookmark.readProgress),
                      ].join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (bookmark.readProgress > 0 &&
                        bookmark.readProgress < 100) ...[
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: bookmark.readProgress / 100.0,
                        minHeight: 2.5,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ],
                    if (bookmark.labels.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: bookmark.labels
                            .map(
                              (label) => Chip(
                                label: Text(label),
                                labelStyle: theme.textTheme.labelSmall,
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                                padding: EdgeInsets.zero,
                              ),
                            )
                            .toList(),
                      ),
                    ],
                  ],
                ),
              ),
              if (bookmark.isMarked)
                Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Icon(
                    Icons.star_rounded,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CachedThumbnail extends StatefulWidget {
  final String url;
  final AuthSession session;

  const _CachedThumbnail({required this.url, required this.session});

  @override
  State<_CachedThumbnail> createState() => _CachedThumbnailState();
}

class _CachedThumbnailState extends State<_CachedThumbnail> {
  late Future<Uint8List?> _future;

  @override
  void initState() {
    super.initState();
    _future = ArticleImageCache.instance.fetchImageBytes(
      widget.url,
      session: widget.session,
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _future,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) {
          return const SizedBox.shrink();
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.memory(
            bytes,
            width: 72,
            height: 72,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        );
      },
    );
  }
}
