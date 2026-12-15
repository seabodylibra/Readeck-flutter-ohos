// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import '../services/article_cache_database.dart';
import '../services/article_image_cache.dart';
import '../services/auth_storage.dart';
import '../services/preferences_controller.dart';

class SettingsScreen extends StatefulWidget {
  final PreferencesController? preferencesController;

  const SettingsScreen({super.key, this.preferencesController});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const double _minTtsSpeed = 0.2;
  static const double _maxTtsSpeed = 1.0;
  static const double _normalTtsSpeed = 0.5;
  static const List<String> _supportedTtsLanguages = [
    'auto',
    'zh-CN',
    'en-US',
    'it-IT',
  ];

  static double _engineToDisplay(double engineRate) =>
      engineRate / _normalTtsSpeed;
  static double _displayToEngine(double displaySpeed) =>
      displaySpeed * _normalTtsSpeed;

  late final ArticleCacheDatabase _articleCacheDb;
  late final AuthStorage _authStorage;
  final _endpointController = TextEditingController();
  final _apiKeyController = TextEditingController();
  bool _loading = true;
  bool _clearing = false;
  bool _savingAiSettings = false;
  bool _savingTtsLanguage = false;
  bool _savingTtsSpeed = false;
  String? _error;
  String? _aiSettingsError;
  String _ttsLanguage = 'auto';
  double _ttsSpeed = 0.5;
  int _cacheBytes = 0;

  @override
  void initState() {
    super.initState();
    _articleCacheDb = ArticleCacheDatabase();
    _authStorage = const AuthStorage();
    _loadCacheSize();
    _loadAiSettings();
    _loadTtsLanguage();
    _loadTtsSpeed();
  }

  Future<void> _loadTtsLanguage() async {
    try {
      final language = await _authStorage.readTtsLanguage();
      if (!mounted) return;
      setState(() {
        _ttsLanguage = _supportedTtsLanguages.contains(language)
            ? language!
            : 'auto';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _ttsLanguage = 'auto');
    }
  }

  Future<void> _saveTtsLanguage(String languageCode) async {
    if (!_supportedTtsLanguages.contains(languageCode)) return;
    final s = AppStrings.of(context);

    setState(() => _savingTtsLanguage = true);
    try {
      await _authStorage.writeTtsLanguage(languageCode);
      if (!mounted) return;
      setState(() => _ttsLanguage = languageCode);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.t('已保存朗读语言。', 'TTS language saved.')),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.t('保存朗读语言失败。', 'Failed to save TTS language.')),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingTtsLanguage = false);
    }
  }

  Future<void> _loadTtsSpeed() async {
    try {
      final value = await _authStorage.readTtsSpeed();
      if (!mounted) return;
      setState(
        () => _ttsSpeed = (value ?? 0.5)
            .clamp(_minTtsSpeed, _maxTtsSpeed)
            .toDouble(),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _ttsSpeed = 0.5);
    }
  }

  Future<void> _saveTtsSpeed(double speed) async {
    final normalized = speed.clamp(_minTtsSpeed, _maxTtsSpeed);
    final s = AppStrings.of(context);

    setState(() => _savingTtsSpeed = true);
    try {
      await _authStorage.writeTtsSpeed(normalized);
      if (!mounted) return;
      setState(() => _ttsSpeed = normalized);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.t('已保存朗读语速。', 'TTS speed saved.')),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.t('保存朗读语速失败。', 'Failed to save TTS speed.')),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingTtsSpeed = false);
    }
  }

  @override
  void dispose() {
    _endpointController.dispose();
    _apiKeyController.dispose();
    _articleCacheDb.dispose();
    super.dispose();
  }

  Future<void> _loadAiSettings() async {
    try {
      final endpoint = await _authStorage.readAzureOpenAiEndpoint() ?? '';
      final apiKey = await _authStorage.readAzureOpenAiKey() ?? '';
      if (!mounted) return;
      _endpointController.text = endpoint;
      _apiKeyController.text = apiKey;
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _aiSettingsError = AppStrings.of(context).t(
          '读取 AI 配置失败。',
          'Failed to load AI settings.',
        );
      });
    }
  }

  Future<void> _saveAiSettings() async {
    final s = AppStrings.of(context);
    final endpoint = _endpointController.text.trim();
    final apiKey = _apiKeyController.text.trim();

    setState(() {
      _savingAiSettings = true;
      _aiSettingsError = null;
    });

    try {
      if (endpoint.isEmpty && apiKey.isEmpty) {
        await _authStorage.clearAzureOpenAiSettings();
      } else {
        final parsedUri = Uri.tryParse(endpoint);
        if (parsedUri == null ||
            !parsedUri.isAbsolute ||
            (parsedUri.scheme != 'https' && parsedUri.scheme != 'http')) {
          throw const FormatException('Invalid endpoint URL');
        }
        if (apiKey.isEmpty) {
          throw const FormatException('Missing API key');
        }
        await _authStorage.writeAzureOpenAiSettings(
          endpoint: endpoint,
          apiKey: apiKey,
        );
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.aiSettingsSaved)),
      );
    } on FormatException catch (e) {
      if (!mounted) return;
      setState(() {
        _aiSettingsError = e.message == 'Missing API key'
            ? s.t('请填写 API 密钥，或同时清空两项。', 'Provide an API key or clear both fields.')
            : s.t('请输入有效的 http/https 端点地址。', 'Please enter a valid http/https URL.');
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _aiSettingsError = s.t('保存 AI 配置失败。', 'Failed to save AI settings.');
      });
    } finally {
      if (mounted) setState(() => _savingAiSettings = false);
    }
  }

  Future<void> _loadCacheSize() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final htmlBytes = await _articleCacheDb.getCachedHtmlBytes();
      final imageBytes = await ArticleImageCache.instance.getCacheBytes();
      if (!mounted) return;
      setState(() {
        _cacheBytes = htmlBytes + imageBytes;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = AppStrings.of(context).t(
          '读取缓存大小失败。',
          'Failed to read cache size.',
        );
        _loading = false;
      });
    }
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB'];
    double value = bytes.toDouble();
    int unitIndex = 0;
    while (value >= 1024 && unitIndex < units.length - 1) {
      value /= 1024;
      unitIndex++;
    }
    final decimals = value >= 10 || unitIndex == 0 ? 0 : 1;
    return '${value.toStringAsFixed(decimals)} ${units[unitIndex]}';
  }

  Future<void> _clearArticleCache() async {
    final s = AppStrings.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.clearArticleCache),
        content: Text(s.clearCacheConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.clear),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _clearing = true;
      _error = null;
    });

    try {
      await _articleCacheDb.clearAllArticles();
      await ArticleImageCache.instance.clearCache();
      await _loadCacheSize();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.cacheCleared)),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = s.t('清除缓存失败。', 'Failed to clear cache.'));
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final prefsCtrl = widget.preferencesController;

    return Scaffold(
      appBar: AppBar(title: Text(s.settings)),
      body: RefreshIndicator(
        onRefresh: _loadCacheSize,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontalPad = constraints.maxWidth > 852
                ? (constraints.maxWidth - 820) / 2
                : 16.0;
            return ListView(
              padding: EdgeInsets.fromLTRB(
                horizontalPad,
                16,
                horizontalPad,
                24 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
            if (prefsCtrl != null)
              ListenableBuilder(
                listenable: prefsCtrl,
                builder: (context, _) {
                  final prefs = prefsCtrl.value;
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.appearance,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 12),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.brightness_6_outlined),
                            title: Text(s.appTheme),
                            trailing: DropdownButton<ThemeMode>(
                              value: prefs.themeMode,
                              onChanged: (mode) {
                                if (mode != null) {
                                  prefsCtrl.update(
                                    prefs.copyWith(themeMode: mode),
                                  );
                                }
                              },
                              items: [
                                DropdownMenuItem(
                                  value: ThemeMode.system,
                                  child: Text(s.themeSystem),
                                ),
                                DropdownMenuItem(
                                  value: ThemeMode.light,
                                  child: Text(s.themeLight),
                                ),
                                DropdownMenuItem(
                                  value: ThemeMode.dark,
                                  child: Text(s.themeDarkMode),
                                ),
                              ],
                            ),
                          ),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.translate_outlined),
                            title: Text(s.language),
                            trailing: DropdownButton<String>(
                              value: prefs.localeCode,
                              onChanged: (code) {
                                if (code != null) {
                                  prefsCtrl.update(
                                    prefs.copyWith(localeCode: code),
                                  );
                                }
                              },
                              items: [
                                DropdownMenuItem(
                                  value: 'system',
                                  child: Text(s.languageSystem),
                                ),
                                const DropdownMenuItem(
                                  value: 'zh',
                                  child: Text('简体中文'),
                                ),
                                const DropdownMenuItem(
                                  value: 'en',
                                  child: Text('English'),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.ttsSettings,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.record_voice_over_outlined),
                      title: Text(s.ttsLanguage),
                      trailing: DropdownButton<String>(
                        value: _ttsLanguage,
                        onChanged: _savingTtsLanguage
                            ? null
                            : (value) {
                                if (value != null) _saveTtsLanguage(value);
                              },
                        items: [
                          DropdownMenuItem(
                            value: 'auto',
                            child: Text(
                              s.t('自动（跟随文章）', 'Auto (match article)'),
                            ),
                          ),
                          const DropdownMenuItem(
                            value: 'zh-CN',
                            child: Text('中文 (简体)'),
                          ),
                          const DropdownMenuItem(
                            value: 'en-US',
                            child: Text('English'),
                          ),
                          const DropdownMenuItem(
                            value: 'it-IT',
                            child: Text('Italiano'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${s.ttsSpeed}: ${_engineToDisplay(_ttsSpeed).toStringAsFixed(2)}x',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    Slider(
                      value: _engineToDisplay(_ttsSpeed),
                      min: _engineToDisplay(_minTtsSpeed),
                      max: _engineToDisplay(_maxTtsSpeed),
                      divisions: 16,
                      label: '${_engineToDisplay(_ttsSpeed).toStringAsFixed(2)}x',
                      onChanged: _savingTtsSpeed
                          ? null
                          : (value) => setState(
                              () => _ttsSpeed = _displayToEngine(value),
                            ),
                      onChangeEnd: _savingTtsSpeed
                          ? null
                          : (value) => _saveTtsSpeed(_displayToEngine(value)),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.offlineCache,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.offline_bolt_outlined),
                      title: Text(s.articleCacheSize),
                      subtitle: _loading
                          ? Text(s.t('正在计算…', 'Calculating…'))
                          : _error != null
                          ? Text(_error!)
                          : Text(_formatBytes(_cacheBytes)),
                      trailing: IconButton(
                        tooltip: s.refresh,
                        onPressed: _loading ? null : _loadCacheSize,
                        icon: const Icon(Icons.refresh),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton.tonalIcon(
                        onPressed: (_loading || _clearing)
                            ? null
                            : _clearArticleCache,
                        icon: _clearing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.delete_sweep_outlined),
                        label: Text(s.clearArticleCache),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (prefsCtrl != null)
              ListenableBuilder(
                listenable: prefsCtrl,
                builder: (context, _) {
                  final prefs = prefsCtrl.value;
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.aiPrivacySection,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(s.aiOptInTitle),
                            subtitle: Text(s.aiOptInSubtitle),
                            value: prefs.aiSummaryEnabled,
                            onChanged: (enabled) => prefsCtrl.update(
                              prefs.copyWith(aiSummaryEnabled: enabled),
                            ),
                          ),
                          if (prefs.aiSummaryEnabled) ...[
                            const SizedBox(height: 12),
                            TextField(
                              controller: _endpointController,
                              keyboardType: TextInputType.url,
                              textInputAction: TextInputAction.next,
                              decoration: InputDecoration(
                                labelText: s.endpointUrl,
                                hintText:
                                    'https://<resource>.openai.azure.com/...',
                                border: const OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _apiKeyController,
                              obscureText: true,
                              decoration: InputDecoration(
                                labelText: s.apiKey,
                                border: const OutlineInputBorder(),
                              ),
                            ),
                            if (_aiSettingsError != null) ...[
                              const SizedBox(height: 8),
                              Text(
                                _aiSettingsError!,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            Align(
                              alignment: Alignment.centerRight,
                              child: FilledButton.icon(
                                onPressed: _savingAiSettings
                                    ? null
                                    : _saveAiSettings,
                                icon: _savingAiSettings
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.save_outlined),
                                label: Text(s.saveAiSettings),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.about,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Readeck for HarmonyOS v0.3.4-ohos',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      s.aboutLicenseDesc,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
          },
        ),
      ),
    );
  }
}
