// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:fwfh_svg/fwfh_svg.dart';
import 'package:fwfh_url_launcher/fwfh_url_launcher.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_strings.dart';
import '../models/annotation.dart';
import '../models/auth_session.dart';
import '../models/bookmark.dart';
import '../models/reading_preferences.dart';
import '../ohos/ohos_bridge.dart';
import '../repositories/article_repository.dart';
import '../services/article_cache_database.dart';
import '../services/article_image_cache.dart';
import '../services/article_summary_service.dart';
import '../services/article_tts_service.dart';
import '../services/auth_storage.dart';
import '../services/bookmark_cache_database.dart';
import '../services/html_sanitizer.dart';
import '../services/preferences_controller.dart';
import '../services/readeck_api.dart';
import '../services/tts_chunker.dart';
import 'highlights_screen.dart';

class ArticleScreen extends StatefulWidget {
  final AuthSession session;
  final Bookmark bookmark;
  final ReadeckApi api;
  final PreferencesController? preferencesController;
  final ValueChanged<Bookmark>? onBookmarkUpdated;
  final bool embedded;

  const ArticleScreen({
    super.key,
    required this.session,
    required this.bookmark,
    required this.api,
    this.preferencesController,
    this.onBookmarkUpdated,
    this.embedded = false,
  });

  @override
  State<ArticleScreen> createState() => _ArticleScreenState();
}

class _ArticleScreenState extends State<ArticleScreen>
    with WidgetsBindingObserver {
  late final ArticleCacheDatabase _articleCacheDb;
  late final BookmarkCacheDatabase _bookmarkCacheDb;
  late final ArticleRepository _articleRepository;
  late final ArticleSummaryService _summaryService;
  late final AuthStorage _authStorage;
  late final ArticleTtsService _ttsService;
  late final _ReadeckHtmlWidgetFactory _htmlFactory;
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<int> _progressNotifier = ValueNotifier<int>(0);

  late Bookmark _bookmark;
  String? _html;
  String? _sanitizedHtml;
  List<BookmarkAnnotation> _annotations = const [];
  bool _loading = true;
  bool _summarizing = false;
  bool _ttsBusy = false;
  bool _ttsReady = false;
  bool _ttsPlaying = false;
  String? _activeLanguage;
  String _ttsText = '';
  int _ttsOffset = 0;
  List<TtsChunk> _ttsChunks = const [];
  int _ttsChunkIndex = 0;
  String _preferredTtsLanguage = 'auto';
  bool _fromCache = false;
  String? _error;
  bool _restoredScroll = false;
  int _lastSyncedProgress = 0;
  Timer? _progressDebounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bookmark = widget.bookmark;
    _progressNotifier.value = _bookmark.readProgress;
    _lastSyncedProgress = _bookmark.readProgress;
    _htmlFactory = _ReadeckHtmlWidgetFactory(
      session: widget.session,
      onTapImage: _openImageViewer,
    );
    _articleCacheDb = ArticleCacheDatabase();
    _bookmarkCacheDb = BookmarkCacheDatabase();
    _articleRepository = ArticleRepository(
      api: widget.api,
      cacheDb: _articleCacheDb,
    );
    _summaryService = ArticleSummaryService();
    _authStorage = const AuthStorage();
    _ttsService = ArticleTtsService();
    _ttsService.setCompletionHandler(_onTtsCompleted);
    _ttsService.setErrorHandler(_onTtsError);
    _scrollController.addListener(_onScroll);
    _initializeTts();
    _fetchArticle();
    _loadAnnotations();
  }

  @override
  void didUpdateWidget(covariant ArticleScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bookmark.id != widget.bookmark.id) {
      unawaited(_flushProgress());
      _ttsService.stop();
      setState(() {
        _bookmark = widget.bookmark;
        _progressNotifier.value = _bookmark.readProgress;
        _lastSyncedProgress = _bookmark.readProgress;
        _restoredScroll = false;
        _ttsPlaying = false;
        _annotations = const [];
      });
      _fetchArticle();
      _loadAnnotations();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      unawaited(_flushProgress());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _progressDebounce?.cancel();
    unawaited(_flushProgress());
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _progressNotifier.dispose();
    _summaryService.dispose();
    _ttsService.stop();
    _articleCacheDb.dispose();
    _bookmarkCacheDb.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final maxScroll = _scrollController.position.maxScrollExtent;
    if (maxScroll <= 0) return;
    final pct = ((_scrollController.offset / maxScroll) * 100)
        .round()
        .clamp(0, 100);
    if (pct != _progressNotifier.value) {
      // Update ValueNotifier directly instead of calling setState so scrolling
      // stays at 120Hz without rebuilding the full HtmlWidget tree.
      _progressNotifier.value = pct;
      _progressDebounce?.cancel();
      _progressDebounce = Timer(const Duration(seconds: 2), () {
        unawaited(_flushProgress());
      });
    }
  }

  Future<void> _flushProgress() async {
    final progressToSync = _progressNotifier.value;
    if (progressToSync == _lastSyncedProgress) return;
    _lastSyncedProgress = progressToSync;
    try {
      await _bookmarkCacheDb.updateBookmarkLocal(
        _bookmark.id,
        readProgress: progressToSync,
      );
      await widget.api.updateBookmark(
        _bookmark.id,
        readProgress: progressToSync,
      );
      final updated = _bookmark.copyWith(readProgress: progressToSync);
      _bookmark = updated;
      widget.onBookmarkUpdated?.call(updated);
    } catch (_) {
      // Offline or transient error: local SQLite already has latest progress.
    }
  }

  void _scheduleScrollRestore() {
    if (_restoredScroll || _bookmark.readProgress <= 2) return;
    _restoredScroll = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 220), () {
        if (!mounted || !_scrollController.hasClients) return;
        final maxScroll = _scrollController.position.maxScrollExtent;
        if (maxScroll > 0) {
          final target = (maxScroll * (_bookmark.readProgress / 100.0)).clamp(
            0.0,
            maxScroll,
          );
          _scrollController.jumpTo(target);
        }
      });
    });
  }

  Future<void> _initializeTts() async {
    try {
      await _ttsService.init();
      await _loadPreferredTtsLanguage();
      await _loadPreferredTtsSpeed();
      if (!mounted) return;
      setState(() => _ttsReady = true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _ttsReady = false);
    }
  }

  Future<void> _loadPreferredTtsLanguage() async {
    try {
      final value = await _authStorage.readTtsLanguage();
      if (!mounted) return;
      setState(() {
        _preferredTtsLanguage =
            (value == 'auto' ||
                value == 'zh-CN' ||
                value == 'en-US' ||
                value == 'it-IT')
            ? value!
            : 'auto';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _preferredTtsLanguage = 'auto');
    }
  }

  String _resolveTtsLanguage(String text) {
    if (_preferredTtsLanguage != 'auto') {
      return _preferredTtsLanguage;
    }
    final combined = '${_bookmark.title}\n$text';
    final sample = combined.length > 600 ? combined.substring(0, 600) : combined;
    var cjkCount = 0;
    var letterCount = 0;
    for (final rune in sample.runes) {
      if ((rune >= 0x4E00 && rune <= 0x9FFF) ||
          (rune >= 0x3400 && rune <= 0x4DBF)) {
        cjkCount++;
        letterCount++;
      } else if ((rune >= 0x41 && rune <= 0x5A) ||
          (rune >= 0x61 && rune <= 0x7A)) {
        letterCount++;
      }
    }
    if (letterCount > 0 && (cjkCount / letterCount) >= 0.12) {
      return 'zh-CN';
    }
    return 'en-US';
  }

  Future<void> _loadPreferredTtsSpeed() async {
    try {
      final value = await _authStorage.readTtsSpeed();
      final speed = (value ?? ArticleTtsService.defaultSpeechRate)
          .clamp(0.2, 1.0)
          .toDouble();
      await _ttsService.setSpeechRate(speed);
    } catch (_) {
      await _ttsService.setSpeechRate(ArticleTtsService.defaultSpeechRate);
    }
  }

  void _onTtsCompleted() {
    if (!mounted || !_ttsPlaying || _activeLanguage == null) return;
    if (_ttsChunkIndex + 1 < _ttsChunks.length) {
      final nextIndex = _ttsChunkIndex + 1;
      _continueTtsChunk(nextIndex, _ttsChunks[nextIndex]);
      return;
    }
    _articleRepository.clearTtsState(_bookmark.id, _activeLanguage!);
    setState(() {
      _ttsPlaying = false;
      _ttsBusy = false;
      _ttsOffset = 0;
      _ttsChunks = const [];
      _ttsChunkIndex = 0;
    });
  }

  Future<void> _continueTtsChunk(int chunkIndex, TtsChunk chunk) async {
    _ttsChunkIndex = chunkIndex;
    try {
      final didStart = await _ttsService.speak(
        languageCode: _activeLanguage!,
        text: chunk.text,
      );
      if (!didStart) {
        _onTtsError('Native TTS did not start.');
        return;
      }
      if (!mounted) return;
      _ttsOffset = chunk.start;
      await _articleRepository.saveTtsState(
        id: _bookmark.id,
        languageCode: _activeLanguage!,
        text: _ttsText,
        offset: _ttsOffset,
        isPaused: false,
      );
    } catch (e) {
      _onTtsError('$e');
    }
  }

  void _onTtsError(String _) {
    if (!mounted) return;
    setState(() {
      _ttsPlaying = false;
      _ttsBusy = false;
      _ttsOffset = 0;
      _ttsChunks = const [];
      _ttsChunkIndex = 0;
      _activeLanguage = null;
      _ttsText = '';
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppStrings.of(context).ttsFailed)),
    );
  }

  Future<void> _playOrPauseTts(String requestedLanguageCode) async {
    if (_loading || _html == null || !_ttsReady || _ttsBusy) return;
    final s = AppStrings.of(context);
    setState(() => _ttsBusy = true);
    try {
      final text = await _articleRepository.getOrCreateTtsText(
        _bookmark.id,
        htmlHint: _html,
      );
      if (text.trim().isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.ttsNoText)),
        );
        return;
      }

      final languageCode = requestedLanguageCode == 'auto'
          ? _resolveTtsLanguage(text)
          : requestedLanguageCode;

      if (_ttsPlaying && _activeLanguage == languageCode) {
        setState(() => _ttsPlaying = false);
        await _ttsService.pause();
        await _articleRepository.saveTtsState(
          id: _bookmark.id,
          languageCode: languageCode,
          text: _ttsText,
          offset: _ttsOffset,
          isPaused: true,
        );
        return;
      }

      final offset = await _articleRepository.loadTtsResumeOffset(
        _bookmark.id,
        languageCode,
        text,
      );
      final chunks = const TtsChunker(maxChunkLength: 360).chunk(
        text,
        startOffset: offset,
      );
      if (chunks.isEmpty) {
        await _articleRepository.clearTtsState(_bookmark.id, languageCode);
        return;
      }

      _ttsChunks = chunks;
      _ttsChunkIndex = 0;
      final firstChunk = chunks.first;
      _ttsOffset = firstChunk.start;
      final didStart = await _ttsService.speak(
        languageCode: languageCode,
        text: firstChunk.text,
      );
      if (!didStart) {
        _onTtsError('Native TTS did not start.');
        return;
      }
      await _articleRepository.saveTtsState(
        id: _bookmark.id,
        languageCode: languageCode,
        text: text,
        offset: _ttsOffset,
        isPaused: false,
      );
      if (!mounted) return;
      setState(() {
        _ttsText = text;
        _activeLanguage = languageCode;
        _ttsPlaying = true;
      });
    } catch (e) {
      _onTtsError('$e');
    } finally {
      if (mounted) setState(() => _ttsBusy = false);
    }
  }

  Future<void> _stopTts() async {
    setState(() {
      _ttsPlaying = false;
      _ttsBusy = false;
      _activeLanguage = null;
      _ttsChunks = const [];
      _ttsChunkIndex = 0;
    });
    await _ttsService.stop();
  }

  Future<void> _summarizeArticle() async {
    final s = AppStrings.of(context);
    final aiAllowed =
        widget.preferencesController?.value.aiSummaryEnabled ?? false;
    if (!aiAllowed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.aiDisabledHint)),
      );
      return;
    }

    if (_html == null || _html!.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.noArticleContent)),
      );
      return;
    }

    setState(() => _summarizing = true);
    try {
      final cachedSummary = await _articleCacheDb.fetchArticleSummary(
        _bookmark.id,
      );
      if (cachedSummary != null && cachedSummary.trim().isNotEmpty) {
        if (!mounted) return;
        await _showSummaryDialog(cachedSummary);
        return;
      }

      final endpoint = (await _authStorage.readAzureOpenAiEndpoint() ?? '')
          .trim();
      final apiKey = (await _authStorage.readAzureOpenAiKey() ?? '').trim();
      if (endpoint.isEmpty || apiKey.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.aiDisabledHint)),
        );
        return;
      }

      final summary = await _summaryService.summarizeWithAzureOpenAi(
        endpoint: endpoint,
        apiKey: apiKey,
        articleHtml: _sanitizedHtml ?? _html!,
      );
      await _articleCacheDb.upsertArticleSummary(_bookmark.id, summary);
      if (!mounted) return;
      await _showSummaryDialog(summary);
    } on ArticleSummaryException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.t('AI 摘要生成失败。', 'Failed to summarize this article.')),
        ),
      );
    } finally {
      if (mounted) setState(() => _summarizing = false);
    }
  }

  Future<void> _showSummaryDialog(String summary) async {
    final s = AppStrings.of(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.articleSummary),
        content: SingleChildScrollView(child: SelectableText(summary)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.close),
          ),
        ],
      ),
    );
  }

  Future<void> _fetchArticle() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _articleRepository.loadArticle(_bookmark.id);
      if (!mounted) return;
      setState(() {
        _html = result.html;
        _sanitizedHtml = HtmlSanitizer.sanitize(
          result.html,
          stripDuplicateTitle: _bookmark.title,
        );
        _fromCache = result.fromCache;
        _loading = false;
      });
      _scheduleScrollRestore();
    } on ReadeckApiException catch (e) {
      if (!mounted) return;
      final s = AppStrings.of(context);
      setState(() {
        _fromCache = false;
        _error = e.statusCode == 404
            ? s.noArticleContent
            : '${s.loadArticleFailed} (${e.statusCode})';
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _fromCache = false;
        _error = AppStrings.of(context).loadArticleFailed;
        _loading = false;
      });
    }
  }

  Future<void> _loadAnnotations() async {
    try {
      final remote = await widget.api.getAnnotations(_bookmark.id);
      await _articleCacheDb.replaceAnnotations(_bookmark.id, remote);
      if (!mounted) return;
      setState(() => _annotations = remote);
    } catch (_) {
      try {
        final cached = await _articleCacheDb.fetchAnnotations(_bookmark.id);
        if (!mounted) return;
        setState(() => _annotations = cached);
      } catch (_) {
        // Ignore offline annotation read errors.
      }
    }
  }

  Future<void> _toggleFavorite() async {
    final nextMarked = !_bookmark.isMarked;
    try {
      await widget.api.updateBookmark(_bookmark.id, isMarked: nextMarked);
      await _bookmarkCacheDb.updateBookmarkLocal(
        _bookmark.id,
        isMarked: nextMarked,
      );
      final updated = _bookmark.copyWith(isMarked: nextMarked);
      if (!mounted) return;
      setState(() => _bookmark = updated);
      widget.onBookmarkUpdated?.call(updated);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppStrings.of(context).t('更新收藏状态失败。', 'Failed to update favorite.')),
        ),
      );
    }
  }

  Future<void> _toggleArchive() async {
    final nextArchived = !_bookmark.isArchived;
    try {
      await widget.api.updateBookmark(_bookmark.id, isArchived: nextArchived);
      await _bookmarkCacheDb.updateBookmarkLocal(
        _bookmark.id,
        isArchived: nextArchived,
      );
      final updated = _bookmark.copyWith(isArchived: nextArchived);
      if (!mounted) return;
      setState(() => _bookmark = updated);
      widget.onBookmarkUpdated?.call(updated);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppStrings.of(context).t('更新归档状态失败。', 'Failed to update archive.')),
        ),
      );
    }
  }

  Future<void> _showEditMetadataDialog() async {
    final s = AppStrings.of(context);
    final titleCtrl = TextEditingController(text: _bookmark.title);
    final labelsCtrl = TextEditingController(text: _bookmark.labels.join(', '));
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.editMetadata),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleCtrl,
              decoration: InputDecoration(
                labelText: s.t('标题', 'Title'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: labelsCtrl,
              decoration: InputDecoration(
                labelText: s.bookmarkLabelsOptional,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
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
    if (saved != true || !mounted) {
      titleCtrl.dispose();
      labelsCtrl.dispose();
      return;
    }
    final newTitle = titleCtrl.text.trim();
    final newLabels = labelsCtrl.text
        .split(RegExp(r'[,，]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    titleCtrl.dispose();
    labelsCtrl.dispose();

    try {
      await widget.api.updateBookmark(
        _bookmark.id,
        title: newTitle.isEmpty ? null : newTitle,
        labels: newLabels,
      );
      await _bookmarkCacheDb.updateBookmarkLocal(
        _bookmark.id,
        title: newTitle.isEmpty ? null : newTitle,
        labels: newLabels,
      );
      final updated = _bookmark.copyWith(
        title: newTitle.isEmpty ? _bookmark.title : newTitle,
        labels: newLabels,
      );
      if (!mounted) return;
      setState(() => _bookmark = updated);
      widget.onBookmarkUpdated?.call(updated);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.t('保存元数据失败。', 'Failed to save metadata.')),
        ),
      );
    }
  }

  Future<void> _showCreateAnnotationDialog({String initialText = ''}) async {
    final s = AppStrings.of(context);
    final quoteCtrl = TextEditingController(text: initialText);
    final noteCtrl = TextEditingController();
    String selectedColor = 'yellow';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(s.addHighlight),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: quoteCtrl,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: s.highlightQuote,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteCtrl,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: s.highlightNoteOptional,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Text(s.highlightColor),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final c in const ['yellow', 'blue', 'green', 'red'])
                      ChoiceChip(
                        avatar: CircleAvatar(
                          radius: 6,
                          backgroundColor: annotationAccentColor(c),
                        ),
                        label: Text(c),
                        selected: selectedColor == c,
                        onSelected: (_) =>
                            setDialogState(() => selectedColor = c),
                      ),
                  ],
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
      ),
    );

    final quote = quoteCtrl.text.trim();
    final note = noteCtrl.text.trim();
    quoteCtrl.dispose();
    noteCtrl.dispose();

    if (confirmed != true || quote.isEmpty || !mounted) return;
    try {
      await widget.api.createAnnotation(
        _bookmark.id,
        text: quote,
        color: selectedColor,
        note: note,
      );
      await _loadAnnotations();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.highlightCreated)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.t('保存高亮失败。', 'Failed to save highlight.')),
        ),
      );
    }
  }

  Future<void> _showAnnotationsSheet() async {
    final s = AppStrings.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${s.highlights} (${_annotations.length})',
                      style: Theme.of(ctx).textTheme.titleMedium,
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _showCreateAnnotationDialog();
                    },
                    icon: const Icon(Icons.add),
                    label: Text(s.add),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_annotations.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: Text(s.noHighlights)),
                )
              else
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(ctx).size.height * 0.55,
                  ),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _annotations.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, index) {
                      final item = _annotations[index];
                      return Card(
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border(
                              left: BorderSide(
                                color: annotationAccentColor(item.color),
                                width: 4,
                              ),
                            ),
                          ),
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(item.text),
                              if (item.note.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  item.note,
                                  style: Theme.of(ctx).textTheme.bodySmall,
                                ),
                              ],
                              Align(
                                alignment: Alignment.centerRight,
                                child: IconButton(
                                  tooltip: s.delete,
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    size: 18,
                                  ),
                                  onPressed: () async {
                                    Navigator.of(ctx).pop();
                                    try {
                                      await widget.api.deleteAnnotation(
                                        _bookmark.id,
                                        item.id,
                                      );
                                      await _loadAnnotations();
                                    } catch (_) {}
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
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

  Future<void> _showTypographySheet() async {
    final prefsCtrl = widget.preferencesController;
    if (prefsCtrl == null) return;
    final s = AppStrings.of(context);
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: prefsCtrl,
        builder: (ctx, _) {
          final prefs = prefsCtrl.value;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.readerSettings,
                    style: Theme.of(ctx).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 16),
                  Text('${s.fontSize}: ${prefs.readerFontSize.round()} pt'),
                  Slider(
                    value: prefs.readerFontSize,
                    min: 13,
                    max: 26,
                    divisions: 13,
                    onChanged: (v) =>
                        prefsCtrl.update(prefs.copyWith(readerFontSize: v)),
                  ),
                  Text(
                    '${s.lineHeight}: ${prefs.readerLineHeight.toStringAsFixed(2)}',
                  ),
                  Slider(
                    value: prefs.readerLineHeight,
                    min: 1.25,
                    max: 2.2,
                    divisions: 19,
                    onChanged: (v) =>
                        prefsCtrl.update(prefs.copyWith(readerLineHeight: v)),
                  ),
                  const SizedBox(height: 8),
                  Text(s.readerTheme),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        label: Text(s.themeAuto),
                        selected: prefs.readerTheme == ReaderColorTheme.auto,
                        onSelected: (_) => prefsCtrl.update(
                          prefs.copyWith(readerTheme: ReaderColorTheme.auto),
                        ),
                      ),
                      ChoiceChip(
                        label: Text(s.themePaper),
                        selected: prefs.readerTheme == ReaderColorTheme.paper,
                        onSelected: (_) => prefsCtrl.update(
                          prefs.copyWith(readerTheme: ReaderColorTheme.paper),
                        ),
                      ),
                      ChoiceChip(
                        label: Text(s.themeSepia),
                        selected: prefs.readerTheme == ReaderColorTheme.sepia,
                        onSelected: (_) => prefsCtrl.update(
                          prefs.copyWith(readerTheme: ReaderColorTheme.sepia),
                        ),
                      ),
                      ChoiceChip(
                        label: Text(s.themeDark),
                        selected: prefs.readerTheme == ReaderColorTheme.dark,
                        onSelected: (_) => prefsCtrl.update(
                          prefs.copyWith(readerTheme: ReaderColorTheme.dark),
                        ),
                      ),
                      ChoiceChip(
                        label: Text(s.themeAmoled),
                        selected: prefs.readerTheme == ReaderColorTheme.amoled,
                        onSelected: (_) => prefsCtrl.update(
                          prefs.copyWith(readerTheme: ReaderColorTheme.amoled),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openOriginalUrl() async {
    if (!HtmlSanitizer.isSafeUrl(_bookmark.url)) return;
    final uri = Uri.tryParse(_bookmark.url);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _shareBookmark() async {
    final s = AppStrings.of(context);
    final openedNative = await OhosShareBridge.instance.shareLink(
      url: _bookmark.url,
      title: _bookmark.title,
    );
    if (!openedNative && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.linkCopied)),
      );
    }
  }

  Future<void> _copyLink() async {
    await Clipboard.setData(ClipboardData(text: _bookmark.url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppStrings.of(context).linkCopied)),
    );
  }

  (Color?, Color?) _resolveReaderColors(
    BuildContext context,
    ReaderColorTheme readerTheme,
  ) {
    final scheme = Theme.of(context).colorScheme;
    switch (readerTheme) {
      case ReaderColorTheme.paper:
        return (const Color(0xFFFAFAFA), const Color(0xFF1A1A1A));
      case ReaderColorTheme.sepia:
        return (const Color(0xFFF6EFE2), const Color(0xFF3A2F20));
      case ReaderColorTheme.dark:
        return (const Color(0xFF1B1D21), const Color(0xFFE3E6EB));
      case ReaderColorTheme.amoled:
        return (Colors.black, const Color(0xFFEAEAEA));
      case ReaderColorTheme.auto:
        return (scheme.surface, scheme.onSurface);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final prefs =
        widget.preferencesController?.value ?? const ReadingPreferences();
    final (bgColor, fgColor) = _resolveReaderColors(context, prefs.readerTheme);

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        primary: !widget.embedded,
        automaticallyImplyLeading: !widget.embedded,
        title: Text(_bookmark.title, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            icon: Icon(
              _bookmark.isMarked ? Icons.star_rounded : Icons.star_outline,
            ),
            tooltip: _bookmark.isMarked ? s.unmarkFavorite : s.markFavorite,
            onPressed: _toggleFavorite,
          ),
          IconButton(
            icon: Icon(
              _ttsPlaying ? Icons.pause_circle_filled : Icons.record_voice_over,
            ),
            tooltip: s.ttsPlayPause,
            onPressed: (_loading || _summarizing || !_ttsReady)
                ? null
                : () => _playOrPauseTts(_preferredTtsLanguage),
          ),
          IconButton(
            icon: Badge(
              isLabelVisible: _annotations.isNotEmpty,
              label: Text('${_annotations.length}'),
              child: const Icon(Icons.border_color_outlined),
            ),
            tooltip: s.highlights,
            onPressed: _showAnnotationsSheet,
          ),
          IconButton(
            icon: const Icon(Icons.text_fields),
            tooltip: s.readerSettings,
            onPressed: _showTypographySheet,
          ),
          PopupMenuButton<String>(
            onSelected: (action) {
              switch (action) {
                case 'archive':
                  _toggleArchive();
                case 'edit':
                  _showEditMetadataDialog();
                case 'highlight':
                  _showCreateAnnotationDialog();
                case 'share':
                  _shareBookmark();
                case 'copy':
                  _copyLink();
                case 'open':
                  _openOriginalUrl();
                case 'summarize':
                  _summarizeArticle();
              }
            },
            itemBuilder: (ctx) => [
              PopupMenuItem(
                value: 'archive',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    _bookmark.isArchived
                        ? Icons.unarchive_outlined
                        : Icons.archive_outlined,
                  ),
                  title: Text(_bookmark.isArchived ? s.unarchive : s.archive),
                ),
              ),
              PopupMenuItem(
                value: 'edit',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.edit_outlined),
                  title: Text(s.editMetadata),
                ),
              ),
              PopupMenuItem(
                value: 'highlight',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.note_add_outlined),
                  title: Text(s.addHighlight),
                ),
              ),
              PopupMenuItem(
                value: 'share',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.share_outlined),
                  title: Text(s.shareLink),
                ),
              ),
              PopupMenuItem(
                value: 'copy',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.copy_outlined),
                  title: Text(s.copyLink),
                ),
              ),
              PopupMenuItem(
                value: 'open',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.open_in_browser),
                  title: Text(s.openOriginal),
                ),
              ),
              if (prefs.aiSummaryEnabled)
                PopupMenuItem(
                  value: 'summarize',
                  child: ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.summarize_outlined),
                    title: Text(s.summarizeArticle),
                  ),
                ),
            ],
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(3),
          child: ValueListenableBuilder<int>(
            valueListenable: _progressNotifier,
            builder: (context, progress, _) => LinearProgressIndicator(
              value: progress / 100.0,
              minHeight: 3,
            ),
          ),
        ),
      ),
      body: _buildBody(context, prefs, fgColor),
      bottomNavigationBar: _ttsPlaying
          ? Material(
              elevation: 4,
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.graphic_eq),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '${s.t('正在朗读', 'Reading aloud')} (${_activeLanguage ?? _preferredTtsLanguage})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.pause),
                        onPressed: () =>
                            _playOrPauseTts(_activeLanguage ?? _preferredTtsLanguage),
                      ),
                      IconButton(
                        icon: const Icon(Icons.stop),
                        onPressed: _stopTts,
                      ),
                    ],
                  ),
                ),
              ),
            )
          : null,
    );
  }

  Widget _buildBody(
    BuildContext context,
    ReadingPreferences prefs,
    Color? fgColor,
  ) {
    final s = AppStrings.of(context);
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
                onPressed: _fetchArticle,
                child: Text(s.retry),
              ),
            ],
          ),
        ),
      );
    }

    final bottomInset = _ttsPlaying ? 16.0 : MediaQuery.paddingOf(context).bottom;

    return Column(
      children: [
        if (_fromCache)
          Container(
            width: double.infinity,
            color: Theme.of(context).colorScheme.secondaryContainer,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              s.offlineArticleBanner,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSecondaryContainer,
              ),
            ),
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final horizontalPad = constraints.maxWidth > 780
                  ? (constraints.maxWidth - 740) / 2
                  : 20.0;
              return Scrollbar(
                controller: _scrollController,
                child: SelectionArea(
                  child: RepaintBoundary(
                    child: CustomScrollView(
                      controller: _scrollController,
                      slivers: [
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            horizontalPad,
                            16,
                            horizontalPad,
                            0,
                          ),
                          sliver: SliverToBoxAdapter(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _bookmark.title,
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall
                                      ?.copyWith(
                                        fontWeight: FontWeight.bold,
                                        color: fgColor,
                                      ),
                                ),
                                const SizedBox(height: 8),
                                ValueListenableBuilder<int>(
                                  valueListenable: _progressNotifier,
                                  builder: (context, progress, _) => Text(
                                    [
                                      if (_bookmark.siteName.isNotEmpty)
                                        _bookmark.siteName,
                                      if (_bookmark.readingTime > 0)
                                        s.minRead(_bookmark.readingTime),
                                      s.readProgressLabel(progress),
                                    ].join(' · '),
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: fgColor?.withValues(alpha: 0.7),
                                        ),
                                  ),
                                ),
                                if (_bookmark.labels.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: _bookmark.labels
                                        .map((label) => Chip(label: Text(label)))
                                        .toList(),
                                  ),
                                ],
                                const Divider(height: 28),
                              ],
                            ),
                          ),
                        ),
                        SliverPadding(
                          padding: EdgeInsets.symmetric(
                            horizontal: horizontalPad,
                          ),
                          sliver: HtmlWidget(
                            _sanitizedHtml ?? '',
                            renderMode: RenderMode.sliverList,
                            baseUrl: Uri.parse(widget.session.baseUrl),
                            textStyle: TextStyle(
                              fontSize: prefs.readerFontSize,
                              height: prefs.readerLineHeight,
                              color: fgColor,
                            ),
                            factoryBuilder: () => _htmlFactory,
                            onTapUrl: (url) async {
                              if (!HtmlSanitizer.isSafeUrl(url)) return true;
                              final uri = Uri.tryParse(url);
                              if (uri != null && await canLaunchUrl(uri)) {
                                await launchUrl(
                                  uri,
                                  mode: LaunchMode.externalApplication,
                                );
                              }
                              return true;
                            },
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: SizedBox(height: 56 + bottomInset),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  void _openImageViewer(Uint8List bytes) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            Center(
              child: InteractiveViewer(
                minScale: 0.5,
                maxScale: 5.0,
                child: Image.memory(bytes),
              ),
            ),
            Positioned(
              top: 16,
              right: 16,
              child: SafeArea(
                child: IconButton.filledTonal(
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(Icons.close),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReadeckHtmlWidgetFactory extends WidgetFactory
    with SvgFactory, UrlLauncherFactory {
  final AuthSession session;
  final ValueChanged<Uint8List> onTapImage;

  _ReadeckHtmlWidgetFactory({
    required this.session,
    required this.onTapImage,
  });

  @override
  Widget? buildImageWidget(BuildTree meta, ImageSource src) {
    final url = src.url;
    if (url.isEmpty || url.startsWith('data:')) {
      return super.buildImageWidget(meta, src);
    }
    return _AuthenticatedCachedImage(
      url: url,
      session: session,
      onTap: onTapImage,
    );
  }
}

class _AuthenticatedCachedImage extends StatefulWidget {
  final String url;
  final AuthSession session;
  final ValueChanged<Uint8List> onTap;

  const _AuthenticatedCachedImage({
    required this.url,
    required this.session,
    required this.onTap,
  });

  @override
  State<_AuthenticatedCachedImage> createState() =>
      _AuthenticatedCachedImageState();
}

class _AuthenticatedCachedImageState extends State<_AuthenticatedCachedImage> {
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
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) {
          return const SizedBox.shrink();
        }
        return GestureDetector(
          onTap: () => widget.onTap(bytes),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(
                bytes,
                fit: BoxFit.contain,
                gaplessPlayback: true,
                filterQuality: FilterQuality.medium,
              ),
            ),
          ),
        );
      },
    );
  }
}
