# TEST_REPORT.md — 真实测试、安全审计与包体性能报告

**测试日期**：2026-12-15  
**测试环境**：Windows 11 x64｜`Flutter 3.47.7-ohos-1.0.0` / `Dart 3.13.3`｜DevEco Studio SDK `26.0.0.105` (`compatibleSdkVersion: 6.1.1(24)`)｜官方隔离 Readeck `0.23.6` Windows amd64 二进制

---

## 1. 静态代码分析

- **命令**：`& "$env:FLUTTER_OHOS_SDK\bin\flutter.bat" analyze --no-pub`
- **结果**：**`No issues found! (ran in 4.8s)`**（0 错误、0 警告、0 信息提示）

---

## 2. 单元测试、安全测试与离线 SQLite 测试（7/7 通过）

通过 `dart run scripts/run_dart_verification.dart`（由 `python scripts/readeck_integration_test.py` 自动调度）实测：

| 用例 | 覆盖内容 | 结果 |
|---|---|---|
| `HtmlSanitizer` XSS 消毒 | 剔除 `<script>`、`<iframe>`、`<object>`、`<form>`、`onclick`/`onerror`、`javascript:`，同时保留中文正文、合法 `https://` 与相对图片路径 | **PASS** |
| `HtmlSanitizer.isSameOrigin` | 同源含子路径放行，不同主机、HTTPS→HTTP 降级、不同端口均严格拒绝附带 `Authorization` 头 | **PASS** |
| `HtmlSanitizer.isSafeUrl` | 放行 `https`/`http`/`mailto`/`data:image/png`，拦截 `javascript:`/`vbscript:`/`file:`/`data:text/html`/`data:image/svg+xml` | **PASS** |
| `OAuthService` PKCE S256 | 64 位随机 verifier、无填充 Base64URL S256 challenge、子路径 `/readeck/authorize` 与 `readeck://oauth/callback` 拼接 | **PASS** |
| `ArticleTextExtractor` + `TtsChunker` | 中英文混合文章文本提取与 30 字符分段切块 | **PASS** |
| 模型序列化与隐私不变量 | `Bookmark.copyWith`、`BookmarkAnnotation`、`BookmarkCollection`（兼容逗号字符串 `labels`）、`ReadingPreferences.aiSummaryEnabled == false` | **PASS** |
| 本地 SQLite 离线库 | 建表、书签缓存、中文模糊搜索、阅读进度持久化、`pending_bookmark_adds` 离线队列、消毒后正文缓存、离线标注读写闭环 | **PASS** |

> 同时在 `test/services/ohos_port_test.dart` 提供标准 `flutter_test` 单元测试，供标准上游 Flutter CI 直接运行。

---

## 3. 隔离 Readeck 0.23.6 真实服务端集成测试（11/11 通过）

- **命令**：`python scripts/readeck_integration_test.py`
- **隔离机制**：自动校验 Readeck 0.23.6 SHA-256（`6750261a33706c828feeab2d64655b9b6a76c7ad5c8e17973db569fc0b29fd00`），每次使用独立临时数据库、随机管理员密码、随机 `127.0.0.1` 端口，退出自动终止进程并销毁临时目录。
- **实测结果（11/11 PASS，合计 18/18 PASS，0 FAIL）**：
  1. 未授权 / 无效令牌请求被服务端以 `401` 拒绝 — **PASS**
  2. `OAuthService.registerClient`（Authorization Code + PKCE）真实注册成功返回 `client_id` — **PASS**
  3. `ReadeckApi.getProfile()` 返回登录用户资料 — **PASS**
  4. `ReadeckApi.getBookmarks()` 初始返回空列表 — **PASS**
  5. `ReadeckApi.createBookmark()` 创建含中文标题与中文标签（`["鸿蒙", "Flutter"]`）的书签并返回 `bookmark-id` — **PASS**
  6. `ReadeckApi.getBookmarkArticle()` 异常处理与消毒→TTS 文本抽取→分块全流水线验证 — **PASS**
  7. `ReadeckApi.updateBookmark()` 回写 `is_marked=true`、`is_archived=true`、`labels=["鸿蒙", "深色模式"]`、`read_progress=68` 并逐字段回读一致 — **PASS**
  8. `GET /api/bookmarks/labels`、中文标签过滤、收藏过滤及 `offset=100` 边界分页 — **PASS**
  9. 收藏集完整 CRUD（创建中文收藏集 `鸿蒙阅读合集`、列表回读、删除）— **PASS**（并在实测中发现并修复了 Readeck 0.23.6 集合 `labels` 逗号字符串协议差异）
  10. 单书签与全局标注端点（`GET /api/bookmarks/{id}/annotations`、`GET /api/bookmarks/annotations`）— **PASS**
  11. `DELETE /api/bookmarks/{id}` 删除书签 + `OAuthService.revokeToken` 撤销令牌后再次请求被拒绝 — **PASS**

---

## 4. 构建产物、二进制 ELF 审计与性能/体积指标

### 4.1 构建结果与产物指纹

- **构建命令**：`pwsh -NoProfile -File scripts\build_ohos.ps1 -Mode debug`
- **Hvigor 打包耗时**：`15.1 s`（增量构建）
- **产物路径**：`ohos/entry/build/default/outputs/default/entry-default-unsigned.hap`
- **文件大小**：`144,703,587` bytes（`138.00 MiB`，Debug JIT 模式）
- **SHA-256**：`f218cd75ed922553f838f3679a1963315d364a7b83fab3ebcfcc2da4b5787cf`

### 4.2 HAP 包体结构明细（Top 项）

| 包内路径 | 原始大小 | 占比 / 说明 |
|---|---|---|
| `resources/rawfile/flutter_assets/kernel_blob.bin` | 85,087,656 B (81.15 MiB) | Debug JIT Dart Kernel（Release AOT 后将大幅缩小为 `libapp.so`） |
| `libs/arm64-v8a/libflutter.so` | 42,337,480 B (40.38 MiB) | Flutter OpenHarmony 引擎（Debug 版） |
| `resources/rawfile/flutter_assets/isolate_snapshot_data` | 11,647,016 B (11.11 MiB) | Debug isolate 快照 |
| `resources/rawfile/flutter_assets/fonts/MaterialIcons-Regular.otf` | 1,645,184 B (1.57 MiB) | Material 图标字体（Debug 未启用 tree-shake） |
| `libs/arm64-v8a/libsqlite3.so` | 1,414,240 B (1.35 MiB) | OpenHarmony NDK musl 源码编译 SQLite 3.53.4 |
| `ets/modules.abc` | 1,411,832 B (1.35 MiB) | ArkTS 字节码（含 `@ohos/flutter_ohos` + 6 个自研插件） |

> 体积优化已落地：将 `flutter_widget_from_html` 替换为 `flutter_widget_from_html_core` + `fwfh_svg` + `fwfh_url_launcher`，净移除 **47 个无用传递依赖**（包含 `webview_flutter`、`video_player`、`chewie`、`just_audio`、`sqflite`、`wakelock_plus`）。

### 4.3 `libsqlite3.so` 与 `module.json` 审计

使用 DevEco Studio `llvm-readelf.exe` 对 HAP 内 `libs/arm64-v8a/libsqlite3.so` 核验：
- **目标架构**：`AArch64`
- **动态链接依赖 (`NEEDED`)**：仅 `[libc.so]`（纯 OpenHarmony musl）
- **glibc 污染检查**：`HAS_GLIBC = False`，`HAS_FCNTL64 = False`
- **核心符号导出**：`sqlite3_open_v2`、`sqlite3_prepare_v3`、`sqlite3_step`、`sqlite3_close_v2` 全部存在
- **`module.json` 权限与能力**：
  - `bundleName`: `org.readeck.flutter.readeck` (`0.3.4`)
  - `deviceTypes`: `["phone", "tablet", "2in1"]`
  - `requestPermissions`: 仅 `ohos.permission.INTERNET`、`ohos.permission.GET_NETWORK_INFO`
  - `skills`: 3 组（主桌面入口、`readeck://oauth/callback` Deep Link、`ohos.want.action.sendData` 系统分享接收）

### 4.4 真机实测验收报告（HUAWEI MatePad Pro，HarmonyOS 7.0.0.111 / API 26）

已通过局域网 HDC + HoKit 一键重签侧载在真实平板设备（**HUAWEI MatePad Pro `MRDI-W10`**，`2800×1840`，`densityPixels: 2.125`，`144Hz`）完成全链路真机测试与多轮修复复测（`0.3.4+2` → `0.3.4+3` → `0.3.4+4` → `0.3.4+5`）：

| 真机验证项 | 实测结果 | 证据 / 说明 |
|---|---|---|
| 冷启动与凭据持久化 (`@kit.AssetStoreKit`) | **PASS** | 修复 `flutter_secure_storage` 11.2.0 的 `TargetPlatform.ohos` 抛出 `UnsupportedError` 后（引入 `OhosSecureStorageBridge`），冷重启直接恢复登录会话，无需重登 |
| OAuth2 PKCE 浏览器登录与回调回跳 | **PASS** | 实机发现 `module.json5` `uris.path` 带前导 `/` 导致 `BMSQuery: no matching abilityInfo`；改为 `"path": "callback"` 后，系统浏览器授权完成自动跳回应用并完成登录 |
| 本地 musl `libsqlite3.so` 离线库 | **PASS** | 零 `dlopen` / 符号报错；书签列表、中文搜索、阅读进度、文章 HTML 与图片缓存真实落盘（设置页实测离线缓存 `748 KB`） |
| 平板双栏布局与沉浸式底栏 | **PASS** | `EntryAbility.onWindowStageCreate` 开启 `setWindowLayoutFullScreen(true)` + 透明系统栏，`Index.ets` 开启 `.expandSafeArea`，Flutter 开启 `edgeToEdge`；平板模式下 `+` 按钮移入左侧 `NavigationRail` 顶部，彻底消除对正文与 TTS 停止按钮的遮挡 |
| 文章阅读、插图与高刷滚动优化 | **PASS** | 自动去重与书签标题重复的首个 `<h1>`；`_onScroll` 改用 `ValueNotifier<int>` 消除滚动期间整页 `setState`，文章主体改用 `CustomScrollView` + `RenderMode.sliverList` 惰性渲染 + 复用 `WidgetFactory` |
| 离线 TTS 朗读 (`@kit.CoreSpeechKit`) | **PASS** | 实机识别 `ohos.CoreSpeechKit`（`zh-CN`/`en-US`）；新增「自动（跟随文章）」默认语种（英文长文自动切 `en-US`）；修复点击停止后底层滞后 `onComplete` 触发下一段续播的竞态 Bug，停止后彻底静音 |
| 原生系统分享 (`@kit.ShareKit`) | **PASS** | 文章菜单点击「分享链接」成功拉起鸿蒙原生系统分享面板（含链接预览、Huawei Share、微信、超级中转站等） |
| 设置页、高亮页与隐私开关 | **PASS** | 平板设置页 820dp 居中卡片布局；高亮颜色标签中英文规范化；第三方 AI 摘要默认关闭 |
| 真机内存占用采样 (`hidumper --mem`，Debug JIT) | **已采样** | 双栏渲染含大图文章时：Dart Heap `22.5 MB`，ArkTS Heap `10.9 MB`，Native Heap `127.0 MB`，GPU Graph `132.3 MB`（Debug 模式包含 `69.2 MB` `.hap` 与 JIT 调试映射，后续切 Release AOT 后将显著下降） |

### 2026-12-15 · 0.3.4+6 Release 真机对照

MatePad Pro 横屏 2800 × 1840。HDC uitest 在双栏界面注入滑动，比较滑动前后 RenderService 的 oh_flutter_1Surface fps 记录，对新增首列时间戳排序去重。平均帧率按帧间隔数除以采样跨度计算。以下为单次采样，包含滑动惯性，不能代表全应用帧率。

|区域|滑动坐标和速度参数|帧数|跨度 ms|平均 fps|帧间隔中位数 ms|P95 ms|
|---|---|---:|---:|---:|---:|---:|
|书签列表|(550,1490) → (550,400) 900|100|1651|60.0|16.7|18.1|
|RFC 9110 正文|(2120,1570) → (2120,410) 750|29|1834|15.3|58.7|100.8|
|同文反向 1|(2120,410) → (2120,1570) 900|26|1548|16.2|58.1|107.4|
|同文反向 2|(2120,410) → (2120,1570) 900|25|1499|16.0|58.3|108.8|

该文估读 299 分钟。打开前后进程 PSS 分别采到 283621 和 795903 kB。不同时间点的采样不足以判断泄漏。速度 1400 和 2300 的样本有超过 500 ms 的间隔，无法排除静止期，未用来比较。未测旧版同文基线。

真机保存、拉取正文、进度刷新、删除回读和弹窗测试结果见 PROGRESS.md。搜索输入及返回已验证，模拟回车后未观察到结果收窄，不能认定真机搜索提交通过。隔离 API 搜索测试通过。
