# PLAN.md — Readeck Flutter 鸿蒙适配方案与上游选型

## 1. 上游仓库实测对比与选型结论

在独立临时目录克隆并实测对比五个参考仓库：

| 仓库 | 技术栈 | 许可证 | 最近更新 | 本机 Flutter 3.47.7-ohos 实测结果 | 定位 |
|---|---|---|---|---|---|
| [`pviotti/readeck-flutter`](https://github.com/pviotti/readeck-flutter) | Flutter / Dart (`sdk: ^3.11.1`) | GPL-3.0-or-later | 2026-10-15 (`v0.3.4`) | `pub get` 成功；`flutter analyze` **0 问题**；直接依赖仅 10 个，无废弃包 | **选定上游基线** |
| [`shadowfish07/ReadeckAPP`](https://github.com/shadowfish07/ReadeckAPP) | Flutter / Dart (`sdk: >=3.3.1`) | MIT | 2025-08-28 (`v0.8.0`) | `pub get` 暴露 **2 个已停止维护包**（`flutter_command`、`flutter_markdown`）、EOL `sqlite3_flutter_libs`、1 条 analyzer 警告；凭据明文存 `shared_preferences`；依赖树拉入 `webview_flutter`/`video_player`/`chewie` | 放弃作为主干，仅参考中文交互与阅读进度设计 |
| [`seabodylibra/Readeck-ohos`](https://github.com/seabodylibra/Readeck-ohos) | ArkTS 原生 | GPLv3 | 2026-12 | 本机独立目录只读参考（不修改） | 参考鸿蒙 API 映射、Readeck 0.23.6 隔离测试经验 |
| [`readeck/readeck-android`](https://codeberg.org/readeck/readeck-android) | Kotlin / Compose | GPLv3 | 活跃 | 参考官方客户端功能边界（标签、集合、标注、离线、进度同步） | 功能对标参考 |
| [`readeck/readeck`](https://codeberg.org/readeck/readeck) | Go 服务端 | AGPLv3 | 活跃 (`0.23.6`) | 隔离测试服务器实测对象 | API 协议与真机/集成测试基准 |

### 为什么选择 `pviotti/readeck-flutter`

1. **依赖面最小、长期维护成本最低**：仅 10 个直接依赖，无 `freezed`/`build_runner` 代码生成负担，且 5 个原生插件（`path_provider`、`flutter_secure_storage`、`url_launcher`、`app_links`、`flutter_tts`）均天然采用标准 MethodChannel/EventChannel，可在 `ohos/` 侧以零侵入方式完整承接。
2. **现代 Dart 与零警告代码质量**：21 个核心源文件在 Dart 3.13.3 上 0 警告，上游截至 2026-10 持续活跃发布。
3. **安全与离线基线更扎实**：原生自带 OAuth2 PKCE + `flutter_secure_storage` + 双表 SQLite 离线缓存（书签列表 + 文章正文/摘要/TTS 续播位置）。
4. **可扩展补齐日常功能**：结构清晰，易于在不破坏上游业务模型的前提下扩展中文界面、搜索、标签管理、收藏集、高亮标注与笔记、阅读进度同步、系统分享收发、平板自适应布局与安全加固。

## 2. 技术路线与平台隔离架构

```text
Readeck-flutter-ohos/
├── lib/
│   ├── l10n/                  # 中英文双语本地化（跟随系统 / 手动切换）
│   ├── models/                # Bookmark, AuthSession, Annotation, Collection, ReadingPreferences
│   ├── ohos/                  # 鸿蒙专属 Dart 桥接（ShareBridge, PlatformDetect）
│   ├── repositories/          # BookmarkRepository, ArticleRepository（含离线队列与同步）
│   ├── screens/               # Login, Bookmarks(手机/平板自适应), Article, Highlights, Collections, Settings
│   └── services/              # ReadeckApi(全量REST), AuthService(OAuth2+Token), SQLite缓存, 图片离线缓存, TTS, HTML消毒
├── ohos/                      # 独立 HarmonyOS Stage 模型工程 (API 24+ / 6.1.1(24))
│   └── entry/src/main/ets/
│       ├── entryability/EntryAbility.ets
│       └── plugins/
│           ├── PathProviderPlugin.ets      # sandbox dirs
│           ├── SecureStoragePlugin.ets     # @kit.AssetStoreKit 硬件加密凭据库
│           ├── UrlLauncherPlugin.ets       # 外部浏览器（白名单协议校验）
│           ├── AppLinksPlugin.ets          # readeck://oauth/callback 冷/热回跳
│           ├── TtsPlugin.ets               # @kit.CoreSpeechKit 离线语音朗读
│           └── SharePlugin.ets             # @kit.ShareKit 系统分享收发
└── scripts/
    ├── ohos/sqlite_build.dart              # OHOS NDK aarch64-linux-ohos musl 源码构建 SQLite
    ├── patch_ohos_sqlite.ps1               # 自动化打补丁（带 SHA-256 校验）
    ├── build_ohos.ps1                      # 一键构建 debug/profile/release HAP
    ├── check_upstream.ps1                  # 上游更新漂移检查
    └── readeck_integration_test.py         # 隔离 Readeck 0.23.6 真实服务端集成测试
```

## 3. 分阶段实施计划

- **阶段 1–3**：环境勘察、上游实测选型、保留上游 Git 历史克隆、初始化 `ohos/` 工程。
- **阶段 4**：实现 6 个 ArkTS 原生插件 + `sqlite3` OpenHarmony NDK musl 编译链路，完成首次 HAP 冒烟构建。
- **阶段 5**：补齐完整日常可用功能（API Token + OAuth2 双登录、全文搜索/筛选/排序、标签管理、收藏集、文章阅读排版+进度同步+离线图片缓存、高亮标注与笔记、全局高亮视图、系统分享收发、AI 显式授权默认关闭、完整中英文双语、深色/护眼主题、手机/平板双栏自适应）。
- **阶段 6**：搭建隔离 Readeck 0.23.6 测试服务器，运行 Dart 单元测试、真实 API 集成测试、安全测试、离线缓存测试、全量静态分析，并验证最终 Release/Debug HAP 包体结构、`libsqlite3.so` musl 链接及体积指标。
- **阶段 7**：完善所有交付文档（`PROGRESS.md`、`FEATURES.md`、`DEPENDENCIES.md`、`TEST_REPORT.md`、`KNOWN_ISSUES.md`、安装与上游同步说明）并整理清晰可维护的 Git 提交历史。
