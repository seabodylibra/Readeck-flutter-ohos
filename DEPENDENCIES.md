# DEPENDENCIES.md — Flutter 依赖与鸿蒙插件兼容性报告

本报告基于 `pviotti/readeck-flutter`（v0.3.4）的 `pubspec.yaml` 与 `pubspec.lock`，在 `Flutter 3.47.7-ohos-1.0.0`（Dart `3.13.3`）+ HarmonyOS SDK `26.0.0.105`（`compatibleSdkVersion: 6.1.1(24)`）上逐一核验得出。

## 1. 直接依赖与原生能力兼容性总表

| 依赖 / 能力领域 | 上游版本 / 现版本 | 兼容状态 | 鸿蒙实现方式与说明 |
|---|---|---|---|
| `http`（网络请求） | `^1.3.0` | **已兼容** | 纯 Dart `dart:io` HttpClient，直接复用系统 TLS 根证书校验，支持自建 HTTPS / 子路径 |
| `crypto`（PKCE / 哈希） | `^3.0.6` | **已兼容** | 纯 Dart 实现（SHA-256 / PKCE S256），零原生依赖 |
| `html`（HTML 解析与文本抽取） | `^0.15.6` | **已兼容** | 纯 Dart DOM 解析器，用于安全消毒与 TTS 正文提取 |
| `flutter_localizations`（国际化） | `sdk: flutter` | **已兼容** | Flutter SDK 内置，提供完整简体中文 (`zh_CN`) 与英文 (`en_US`) Material 本地化 |
| `flutter_widget_from_html` → **`flutter_widget_from_html_core` + `fwfh_svg` + `fwfh_url_launcher`** | `^0.17.2` / `^0.16.1` | **需要替换（已完成）** | 原 `flutter_widget_from_html` 传递引入 47 个无关依赖（含 `chewie`、`video_player`、`webview_flutter`、`just_audio`、`wakelock_plus`、`material_ui`、`cupertino_ui`），导致 `TargetPlatform.ohos` 穷尽匹配报错且显著膨胀体积。替换为纯 Flutter 的 `flutter_widget_from_html_core` + `fwfh_svg` + `fwfh_url_launcher`，保留完整文章富文本/表格/代码/SVG/图片渲染能力，并自定义 `WidgetFactory` 实现同源鉴权图片头与本地磁盘图片缓存 |
| `path_provider`（文件系统访问） | `^2.1.5` (`2.1.6`) | **自行适配（已完成）** | 通过 `ohos/entry/src/main/ets/plugins/PathProviderPlugin.ets` 承接标准 `plugins.flutter.io/path_provider` MethodChannel，映射到 `UIAbilityContext.tempDir` / `filesDir` / `cacheDir` |
| `flutter_secure_storage`（安全凭据存储） | `^11.2.0` (`11.2.0`) | **自行适配（已完成）** | 通过 `ohos/entry/src/main/ets/plugins/SecureStoragePlugin.ets` 承接 `plugins.it_nomads.com/flutter_secure_storage`，底层调用鸿蒙 **`@kit.AssetStoreKit` (`asset`)** 硬件加密资产库（`DEVICE_FIRST_UNLOCKED`），安全保存 OAuth Token、API Token、PKCE 状态及 AI API Key |
| `url_launcher`（外部链接打开） | `^6.3.0` (`6.3.3`) | **自行适配（已完成）** | 通过 `ohos/entry/src/main/ets/plugins/UrlLauncherPlugin.ets` 承接 `plugins.flutter.io/url_launcher`，严格校验 `https://` / `http://` / `mailto:` 白名单后调用 `UIAbilityContext.startAbility(ohos.want.action.viewData)` |
| `app_links`（OAuth Deep Link 回跳） | `^7.0.0` (`7.2.2`) | **自行适配（已完成）** | 通过 `ohos/entry/src/main/ets/plugins/AppLinksPlugin.ets` 承接 `com.llfbandit.app_links/{messages,events}`，并在 `module.json5` 注册 `readeck://oauth/callback` + `launchType: singleton`，覆盖冷启动 `onCreate` 与热回跳 `onNewWant` |
| `flutter_tts`（离线文字转语音） | `^4.2.2` (`4.2.5`) | **自行适配（已完成）** | 通过 `ohos/entry/src/main/ets/plugins/TtsPlugin.ets` 承接 `flutter_tts` 双向 MethodChannel，底层调用鸿蒙 **`@kit.CoreSpeechKit` (`textToSpeech`)** 离线引擎（支持中文 `zh-CN` 与英文 `en-US`、语速调节、分段播报完成回调与错误回调） |
| `sqlite3`（本地离线数据库） | `^3.5.2` (`3.5.2`) | **自行适配（已完成）** | Flutter OHOS 构建钩子将 OHOS 识别为 Linux ARM64，上游默认下载 glibc 二进制并在鸿蒙 musl 报 `fcntl64: symbol not found`。通过 `scripts/patch_ohos_sqlite.ps1` + `scripts/ohos/sqlite_build.dart` 校验 SHA-256 后拉取 SQLite 3.53.4 amalgamation 源码，使用 DevEco Studio `aarch64-linux-ohos-clang` + musl sysroot + `-Wl,--no-undefined` 静态源码编译，并通过 `llvm-nm` 校全导出符号；其他平台保持上游原生 hook 不变 |
| 系统分享接收 & 分享发送 | 鸿蒙原生插件 | **自行适配（已完成）** | 通过 `ohos/entry/src/main/ets/plugins/SharePlugin.ets`（`org.readeck.flutter/share`）+ `module.json5` `ohos.want.action.sendData` 技能，使用 `@kit.ShareKit` (`systemShare`) 实现从系统浏览器/三方应用接收链接保存书签，以及从 Readeck 调起鸿蒙系统分享面板分享文章链接 |
| 剪贴板 (`Clipboard`) | Flutter 内置 | **已兼容** | Flutter OHOS 引擎 `flutter/platform` 通道内置支持 |
| 图片缓存 | 自研离线磁盘缓存 | **自行适配（已完成）** | `lib/services/article_image_cache.dart` 将文章图片及缩略图按 SHA-256 键缓存至 `cacheDir/image_cache/`，仅向同源 Readeck 实例携带 `Authorization` 头，支持断网离线渲染与设置页一键清理 |
| 应用生命周期 (`WidgetsBindingObserver`) | Flutter 内置 | **已兼容** | Flutter OHOS 引擎自动转发 `EntryAbility` 前后台生命周期，用于在切后台时暂停/保护阅读进度落盘与清理临时状态 |
| WebView | 不需要 | **无需引入** | 文章正文由纯 Flutter `flutter_widget_from_html_core` 渲染（无 WebView 内存开销、无 JS 注入风险），原文跳转通过 `UrlLauncherPlugin` 调用系统浏览器 |
| 后台任务 / 推送通知 | 暂不引入后台常驻服务 | **按需前景同步** | 为降低后台功耗与权限申请，离线新增与进度同步在前景恢复、下拉刷新及网络恢复时自动回放，不驻留后台常驻进程，仅申请 `ohos.permission.INTERNET` 与 `ohos.permission.GET_NETWORK_INFO` 两项普通系统授权权限 |

## 2. 跨平台非侵入性核验

- 所有鸿蒙原生代码严格隔离在 `ohos/` 目录；Dart 侧鸿蒙桥接隔离在 `lib/ohos/`。
- `android/`、`linux/` 目录及构建配置未受任何破坏。
- `scripts/ohos/sqlite_build.dart` 仅在检测到 `aarch64-unknown-linux-ohos-clang` 时激活，Android/Linux/Windows/macOS 仍走上游原生逻辑。
