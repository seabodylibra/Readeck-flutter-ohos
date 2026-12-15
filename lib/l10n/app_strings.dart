// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter/widgets.dart';

/// Lightweight bilingual (Simplified Chinese & English) localization without
/// code-generation overhead, keeping upstream diff minimal.
class AppStrings {
  final bool isZh;

  const AppStrings({required this.isZh});

  static AppStrings of(BuildContext context) {
    final locale = Localizations.maybeLocaleOf(context);
    final isZh = locale != null && locale.languageCode.toLowerCase() == 'zh';
    return AppStrings(isZh: isZh);
  }

  String t(String zh, String en) => isZh ? zh : en;

  // App & Navigation
  String get appTitle => 'Readeck';
  String get bookmarks => t('书签', 'Bookmarks');
  String get unread => t('未读', 'Unread');
  String get favorites => t('收藏', 'Favorites');
  String get archived => t('归档', 'Archive');
  String get allBookmarks => t('全部', 'All');
  String get collections => t('收藏集', 'Collections');
  String get highlights => t('高亮与笔记', 'Highlights');
  String get labels => t('标签', 'Labels');
  String get settings => t('设置', 'Settings');
  String get signOut => t('退出登录', 'Sign out');
  String get signOutConfirm => t('确定要退出当前 Readeck 账号并清除本地凭据吗？', 'Are you sure you want to sign out and clear local credentials?');
  String get cancel => t('取消', 'Cancel');
  String get confirm => t('确认', 'Confirm');
  String get save => t('保存', 'Save');
  String get delete => t('删除', 'Delete');
  String get retry => t('重试', 'Retry');
  String get close => t('关闭', 'Close');
  String get refresh => t('刷新', 'Refresh');
  String get clear => t('清除', 'Clear');
  String get add => t('添加', 'Add');
  String get edit => t('编辑', 'Edit');

  // Login
  String get connectInstance => t('连接你的自建 Readeck 服务器', 'Connect your self-hosted Readeck server');
  String get serverUrl => t('服务器地址', 'Server URL');
  String get serverUrlHint => 'https://readeck.example.com';
  String get enterServerUrl => t('请输入 Readeck 服务器地址', 'Please enter your Readeck server URL');
  String get enterValidUrl => t('请输入有效的 http/https 地址', 'Please enter a valid http/https URL');
  String get insecureHttpWarning => t(
        '当前使用明文 HTTP，令牌与收藏链接将不加密传输。除受信任的内网外请使用 HTTPS。',
        'Plain HTTP sends tokens and links unencrypted. Use HTTPS outside trusted private networks.',
      );
  String get oauthMode => t('OAuth 授权登录', 'OAuth Sign-in');
  String get tokenMode => t('API 令牌登录', 'API Token');
  String get apiToken => t('个人 API 令牌', 'Personal API Token');
  String get apiTokenHint => t('在 Readeck 网页端「设置 → API 令牌」生成', 'Create in Readeck Web: Settings → API Tokens');
  String get enterApiToken => t('请输入 API 令牌', 'Please enter your API token');
  String get signInWithOAuth => t('通过浏览器 OAuth 登录', 'Sign in with OAuth');
  String get signInWithToken => t('使用令牌连接', 'Connect with Token');
  String get finishInBrowser => t('请在系统浏览器完成授权后返回本应用。', 'Finish sign-in in the browser, then return to the app.');
  String get startOver => t('重新开始', 'Start over');
  String get restoreLoginFailed => t('恢复已保存登录态失败。', 'Failed to restore the saved login.');

  // Bookmarks list & search
  String get searchHint => t('搜索标题、正文或标签…', 'Search titles, text, or labels…');
  String get sortNewest => t('最新添加', 'Newest');
  String get sortOldest => t('最早添加', 'Oldest');
  String get sortTitle => t('按标题', 'Title');
  String get sortDuration => t('阅读时长', 'Reading time');
  String get offlineModeBanner => t('当前为离线模式，正在显示本地缓存数据。', 'Offline mode: showing locally cached data.');
  String get emptyBookmarks => t('暂无书签内容，点击右下角添加或从浏览器分享链接。', 'No bookmarks yet. Tap + or share a link from your browser.');
  String get loadBookmarksFailed => t('加载书签列表失败，请检查网络连接。', 'Failed to load bookmarks. Check your connection.');
  String get addBookmark => t('收藏新链接', 'Save Bookmark');
  String get bookmarkUrl => t('网页链接', 'Web URL');
  String get bookmarkTitleOptional => t('标题（可选）', 'Title (optional)');
  String get bookmarkLabelsOptional => t('标签（逗号分隔，可选）', 'Labels (comma-separated, optional)');
  String get bookmarkSaved => t('书签已提交保存。', 'Bookmark saved.');
  String get bookmarkQueuedOffline => t('当前离线，链接已加入本地待同步队列。', 'Offline: link queued locally for sync.');
  String pendingQueueCount(int n) => t('有 $n 条离线待同步链接，点击立即重试', '$n queued offline link(s) pending — tap to sync');
  String get archive => t('归档', 'Archive');
  String get unarchive => t('取消归档', 'Unarchive');
  String get markFavorite => t('设为收藏', 'Favorite');
  String get unmarkFavorite => t('取消收藏', 'Unfavorite');
  String deleteBookmarkConfirm(String title) => t('确定永久删除“$title”吗？此操作不可撤销。', 'Permanently delete "$title"? This cannot be undone.');
  String minRead(int m) => t('约 $m 分钟阅读', '$m min read');
  String readProgressLabel(int p) => t('已读 $p%', '$p% read');
  String get selectArticleHint => t('从左侧列表选择一篇文章开始阅读', 'Select an article from the list to start reading');

  // Article reader
  String get offlineArticleBanner => t('正在查看该文章的离线缓存副本。', 'Showing offline cached copy of this article.');
  String get openOriginal => t('在浏览器中打开原文', 'Open original URL');
  String get shareLink => t('分享链接', 'Share link');
  String get copyLink => t('复制链接', 'Copy link');
  String get linkCopied => t('链接已复制到剪贴板。', 'Link copied to clipboard.');
  String get editMetadata => t('编辑标题与标签', 'Edit title & labels');
  String get readerSettings => t('阅读排版设置', 'Typography & Theme');
  String get fontSize => t('字号', 'Font size');
  String get lineHeight => t('行距', 'Line height');
  String get readerTheme => t('阅读背景', 'Reader theme');
  String get themeAuto => t('跟随主题', 'Auto');
  String get themePaper => t('纸白', 'Paper');
  String get themeSepia => t('护眼米黄', 'Sepia');
  String get themeDark => t('深灰', 'Dark');
  String get themeAmoled => t('纯黑', 'AMOLED');
  String get ttsPlayPause => t('语音朗读 / 暂停', 'Play / Pause TTS');
  String get ttsNoText => t('当前文章没有可朗读的文本。', 'No text available for TTS.');
  String get ttsFailed => t('语音朗读启动失败。', 'TTS playback failed.');
  String get summarizeArticle => t('AI 摘要', 'AI Summary');
  String get articleSummary => t('文章摘要', 'Article Summary');
  String get aiDisabledHint => t('AI 摘要默认关闭。如需启用，请先在「设置 → AI 摘要」明确授权并配置端点。', 'AI summarization is off by default. Explicitly enable it in Settings first.');
  String get loadArticleFailed => t('加载文章正文失败。', 'Failed to load article.');
  String get noArticleContent => t('该书签暂无可阅读的正文内容。', 'No article content available for this bookmark.');
  String get syncProgressSaved => t('阅读进度已同步。', 'Reading progress synced.');

  // Highlights & Annotations
  String get addHighlight => t('添加高亮 / 笔记', 'Add Highlight / Note');
  String get highlightQuote => t('摘录内容', 'Highlighted text');
  String get highlightNoteOptional => t('笔记（可选）', 'Note (optional)');
  String get highlightColor => t('标注颜色', 'Highlight color');
  String get noHighlights => t('暂无高亮与笔记。', 'No highlights or notes yet.');
  String get highlightCreated => t('高亮标注已保存。', 'Highlight saved.');
  String get highlightDeleted => t('高亮标注已删除。', 'Highlight deleted.');
  String get allColors => t('全部颜色', 'All colors');

  // Collections
  String get newCollection => t('新建收藏集', 'New Collection');
  String get collectionName => t('收藏集名称', 'Collection name');
  String get noCollections => t('暂无收藏集。', 'No collections yet.');
  String get clearFilter => t('清除筛选', 'Clear filter');

  // Settings
  String get appearance => t('外观与语言', 'Appearance & Language');
  String get appTheme => t('应用主题', 'App theme');
  String get themeSystem => t('跟随系统', 'System');
  String get themeLight => t('浅色', 'Light');
  String get themeDarkMode => t('深色', 'Dark');
  String get language => t('界面语言', 'Language');
  String get languageSystem => t('跟随系统', 'Follow system');
  String get ttsSettings => t('离线语音朗读 (TTS)', 'Offline Text-to-Speech');
  String get ttsLanguage => t('朗读语言', 'Spoken language');
  String get ttsSpeed => t('朗读语速', 'Spoken speed');
  String get offlineCache => t('离线缓存与存储', 'Offline Cache & Storage');
  String get articleCacheSize => t('离线正文与图片缓存', 'Offline article & image cache');
  String get clearArticleCache => t('清除离线缓存', 'Clear offline cache');
  String get clearCacheConfirm => t('确定删除所有本地离线文章和图片缓存吗？此操作不可撤销。', 'Delete all offline cached articles and images? This cannot be undone.');
  String get cacheCleared => t('离线缓存已清除。', 'Offline cache cleared.');
  String get aiPrivacySection => t('第三方 AI 摘要（默认关闭）', 'Third-Party AI Summary (Off by default)');
  String get aiOptInTitle => t('授权向第三方 AI 发送文章正文', 'Allow sending article text to third-party AI');
  String get aiOptInSubtitle => t('开启后，仅在你主动点击「AI 摘要」时才会向下方配置的端点发送当前文章文本。关闭时绝不发送任何数据。', 'When enabled, article text is sent only when you tap Summarize. Disabled by default for privacy.');
  String get endpointUrl => t('端点地址 (Azure OpenAI / 兼容接口)', 'Endpoint URL');
  String get apiKey => t('API 密钥', 'API Key');
  String get saveAiSettings => t('保存 AI 配置', 'Save AI settings');
  String get aiSettingsSaved => t('AI 配置已安全保存。', 'AI settings saved securely.');
  String get about => t('关于与开源许可', 'About & License');
  String get aboutLicenseDesc => t(
        '基于 pviotti/readeck-flutter (v0.3.4) 移植的鸿蒙 Flutter 客户端。遵循 GNU GPLv3 (GPL-3.0-or-later) 开源协议，零遥测、零广告。',
        'HarmonyOS Flutter client ported from pviotti/readeck-flutter (v0.3.4). Licensed under GNU GPL-3.0-or-later. Zero telemetry, zero ads.',
      );
}
