// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/auth_session.dart';
import '../models/bookmark.dart';
import '../repositories/article_repository.dart';
import '../services/article_cache_database.dart';
import '../services/article_summary_service.dart';
import '../services/tts_chunker.dart';
import '../services/article_tts_service.dart';
import '../services/auth_storage.dart';
import '../services/readeck_api.dart';

class ArticleScreen extends StatefulWidget {
  final AuthSession session;
  final Bookmark bookmark;
  final ReadeckApi api;

  const ArticleScreen({
    super.key,
    required this.session,
    required this.bookmark,
    required this.api,
  });

  @override
  State<ArticleScreen> createState() => _ArticleScreenState();
}

class _ArticleScreenState extends State<ArticleScreen> {
  late final ArticleCacheDatabase _articleCacheDb;
  late final ArticleRepository _articleRepository;
  late final ArticleSummaryService _summaryService;
  late final AuthStorage _authStorage;
  late final ArticleTtsService _ttsService;
  String? _html;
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
  String _preferredTtsLanguage = 'en-US';
  double _preferredTtsSpeed = ArticleTtsService.defaultSpeechRate;
  bool _fromCache = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _articleCacheDb = ArticleCacheDatabase();
    _articleRepository = ArticleRepository(
      api: widget.api,
      cacheDb: _articleCacheDb,
    );
    _summaryService = ArticleSummaryService();
    _authStorage = const AuthStorage();
    _ttsService = ArticleTtsService();
    _ttsService.setCompletionHandler(_onTtsCompleted);
    _ttsService.setErrorHandler(_onTtsError);
    _initializeTts();
    _fetchArticle();
  }

  Future<void> _initializeTts() async {
    try {
      await _ttsService.init();
      await _loadPreferredTtsLanguage();
      await _loadPreferredTtsSpeed();
      if (!mounted) return;
      setState(() => _ttsReady = true);
    } catch (e, st) {
      debugPrint('[TTS] initialization failed: $e\n$st');
      _onTtsError('$e');
    }
  }

  Future<void> _loadPreferredTtsLanguage() async {
    try {
      final value = await _authStorage.readTtsLanguage();
      if (!mounted) return;
      setState(() {
        _preferredTtsLanguage = (value == 'it-IT' || value == 'en-US') ? value! : 'en-US';
      });
      debugPrint('[TTS] preferred language loaded=$_preferredTtsLanguage');
    } catch (_) {
      if (!mounted) return;
      setState(() => _preferredTtsLanguage = 'en-US');
    }
  }

  Future<void> _loadPreferredTtsSpeed() async {
    try {
      final value = await _authStorage.readTtsSpeed();
      final speed = (value ?? ArticleTtsService.defaultSpeechRate).clamp(0.2, 1.0).toDouble();
      await _ttsService.setSpeechRate(speed);
      if (!mounted) return;
      setState(() => _preferredTtsSpeed = speed);
      debugPrint('[TTS] preferred speed loaded=$_preferredTtsSpeed');
    } catch (_) {
      final fallback = ArticleTtsService.defaultSpeechRate;
      await _ttsService.setSpeechRate(fallback);
      if (!mounted) return;
      setState(() => _preferredTtsSpeed = fallback);
    }
  }

  @override
  void dispose() {
    _summaryService.dispose();
    _ttsService.stop();
    _articleCacheDb.dispose();
    super.dispose();
  }

  void _onTtsCompleted() {
    debugPrint('[TTS] UI completion callback activeLanguage=$_activeLanguage chunkIndex=$_ttsChunkIndex totalChunks=${_ttsChunks.length}');
    if (!mounted || _activeLanguage == null) return;

    if (_ttsChunkIndex + 1 < _ttsChunks.length) {
      final nextChunkIndex = _ttsChunkIndex + 1;
      final nextChunk = _ttsChunks[nextChunkIndex];
      _continueTtsChunk(nextChunkIndex, nextChunk);
      return;
    }

    _articleRepository.clearTtsState(widget.bookmark.id, _activeLanguage!);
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
        id: widget.bookmark.id,
        languageCode: _activeLanguage!,
        text: _ttsText,
        offset: _ttsOffset,
        isPaused: false,
      );
    } catch (e, st) {
      debugPrint('[TTS] failed to continue chunk playback: $e\n$st');
      _onTtsError('$e');
    }
  }

  void _onTtsError(String _) {
    debugPrint('[TTS] UI error callback triggered');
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
      const SnackBar(content: Text('TTS failed for this article.')),
    );
  }

  Future<void> _playOrPauseTts(String languageCode) async {
    debugPrint(
      '[TTS] playOrPause tapped language=$languageCode loading=$_loading ttsBusy=$_ttsBusy ttsPlaying=$_ttsPlaying activeLanguage=$_activeLanguage',
    );
    if (_loading || _html == null || !_ttsReady) return;
    if (_ttsBusy) return;

    setState(() => _ttsBusy = true);
    try {
      final text = await _articleRepository.getOrCreateTtsText(
        widget.bookmark.id,
        htmlHint: _html,
      );
      debugPrint('[TTS] extracted text length=${text.length}');
      if (text.trim().isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No text available for TTS.')),
        );
        return;
      }

      if (_ttsPlaying && _activeLanguage == languageCode) {
        debugPrint('[TTS] pausing current playback for language=$languageCode at offset=$_ttsOffset');
        await _ttsService.pause();
        await _articleRepository.saveTtsState(
          id: widget.bookmark.id,
          languageCode: languageCode,
          text: _ttsText,
          offset: _ttsOffset,
          isPaused: true,
        );
        if (!mounted) return;
        setState(() {
          _ttsPlaying = false;
        });
        return;
      }

      final offset = await _articleRepository.loadTtsResumeOffset(
        widget.bookmark.id,
        languageCode,
        text,
      );
      debugPrint('[TTS] resume offset loaded=$offset totalLength=${text.length}');
      final chunks = const TtsChunker(maxChunkLength: 400).chunk(text, startOffset: offset);
      if (chunks.isEmpty) {
        await _articleRepository.clearTtsState(widget.bookmark.id, languageCode);
        if (!mounted) return;
        setState(() {
          _ttsPlaying = false;
          _ttsText = text;
          _ttsOffset = 0;
          _activeLanguage = languageCode;
          _ttsChunks = const [];
          _ttsChunkIndex = 0;
        });
        return;
      }

      _ttsChunks = chunks;
      _ttsChunkIndex = 0;
      final firstChunk = _ttsChunks.first;
      _ttsOffset = firstChunk.start;
      debugPrint('[TTS] chunks prepared count=${_ttsChunks.length} firstChunkLength=${firstChunk.text.length} firstChunkStart=${firstChunk.start}');
      final didStart = await _ttsService.speak(
        languageCode: languageCode,
        text: firstChunk.text,
      );
      if (!didStart) {
        _onTtsError('Native TTS did not start.');
        return;
      }
      await _articleRepository.saveTtsState(
        id: widget.bookmark.id,
        languageCode: languageCode,
        text: text,
        offset: _ttsOffset,
        isPaused: false,
      );
      if (!mounted) return;
      setState(() {
        _ttsText = text;
        _ttsOffset = firstChunk.start;
        _activeLanguage = languageCode;
        _ttsPlaying = true;
      });
      debugPrint('[TTS] UI state updated playing=true activeLanguage=$_activeLanguage');
    } catch (e, st) {
      debugPrint('[TTS] playOrPause failed: $e\n$st');
      _onTtsError('$e');
    } finally {
      if (mounted) {
        setState(() => _ttsBusy = false);
      }
      debugPrint('[TTS] playOrPause completed ttsBusy=$_ttsBusy ttsPlaying=$_ttsPlaying');
    }
  }

  Future<void> _summarizeArticle() async {
    if (_html == null || _html!.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No article content available to summarize.')),
      );
      return;
    }

    setState(() => _summarizing = true);

    try {
      final cachedSummary = await _articleCacheDb.fetchArticleSummary(widget.bookmark.id);
      if (cachedSummary != null && cachedSummary.trim().isNotEmpty) {
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Article summary'),
            content: SingleChildScrollView(child: Text(cachedSummary)),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Close'),
              ),
            ],
          ),
        );
        return;
      }

      final endpoint = await _authStorage.readAzureOpenAiEndpoint();
      final apiKey = await _authStorage.readAzureOpenAiKey();

      final trimmedEndpoint = (endpoint ?? '').trim();
      final trimmedApiKey = (apiKey ?? '').trim();
      debugPrint('Summarizing article with Azure OpenAI endpoint=$trimmedEndpoint');
      if (trimmedEndpoint.isEmpty && trimmedApiKey.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Azure OpenAI endpoint and API key are missing. Add them in Settings.',
            ),
          ),
        );
        return;
      }

      final summary = await _summaryService.summarizeWithAzureOpenAi(
        endpoint: trimmedEndpoint,
        apiKey: trimmedApiKey,
        articleHtml: _html!,
      );
      await _articleCacheDb.upsertArticleSummary(widget.bookmark.id, summary);

      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Article summary'),
          content: SingleChildScrollView(child: Text(summary)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } on ArticleSummaryException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } catch (e, st) {
      debugPrint('Unexpected summarize failure: $e\n$st');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to summarize this article.')),
      );
    } finally {
      if (mounted) {
        setState(() => _summarizing = false);
      }
    }
  }

  Future<void> _fetchArticle() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await _articleRepository.loadArticle(widget.bookmark.id);
      if (!mounted) return;
      setState(() {
        _html = result.html;
        _fromCache = result.fromCache;
        _loading = false;
      });
    } on ReadeckApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _fromCache = false;
        _error = e.statusCode == 404
            ? 'No article content available for this bookmark.'
            : 'Failed to load article (${e.statusCode}).';
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _fromCache = false;
        _error = 'Failed to load article.';
        _loading = false;
      });
    }
  }

  Future<void> _openOriginalUrl() async {
    final uri = Uri.tryParse(widget.bookmark.url);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.bookmark.title,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.record_voice_over),
            tooltip: _preferredTtsLanguage == 'it-IT'
                ? 'Play/Pause spoken reading (Italian)'
                : 'Play/Pause spoken reading (English)',
            onPressed: (_loading || _summarizing || !_ttsReady)
                ? null
                : () => _playOrPauseTts(_preferredTtsLanguage),
          ),
          IconButton(
            icon: _summarizing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.summarize_outlined),
            tooltip: 'Summarize article',
            onPressed: (_loading || _summarizing) ? null : _summarizeArticle,
          ),
          IconButton(
            icon: const Icon(Icons.open_in_browser),
            tooltip: 'Open original URL',
            onPressed: _openOriginalUrl,
          ),
        ],
      ),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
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
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        if (_fromCache)
          MaterialBanner(
            content: const Text('Showing offline copy of this article.'),
            actions: const [SizedBox.shrink()],
          ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: HtmlWidget(
              _html!,
              baseUrl: Uri.parse(widget.session.baseUrl),
              onTapUrl: (url) async {
                final uri = Uri.tryParse(url);
                if (uri != null && await canLaunchUrl(uri)) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
                return true;
              },
            ),
          ),
        ),
      ],
    );
  }
}
