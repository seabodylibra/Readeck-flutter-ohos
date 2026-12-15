# PROGRESS.md — 开发进度与里程碑记录

## 里程碑总览

- **阶段 1 — 本机环境勘察（已完成）**
  - 确认 DevEco Studio 位于 `D:\DevEco-Studio`（HarmonyOS SDK `26.0.0.105` / API 26，含 `hvigor`、`ohpm`、`hdc`、`aarch64-unknown-linux-ohos-clang`）。
  - 发现并复用本机已验证的 Flutter for OpenHarmony SDK：`D:\Projects\HarmonyOS-Dev\flclashohos\.dart_tool\toolchains\flutter-ohos`（`Flutter 3.47.7-ohos-1.0.0` / `Dart 3.13.3`）。
  - 确认 `hdc list targets` 当前无连接设备。

- **阶段 2 — 上游仓库实测对比与选型（已完成）**
  - 在独立临时目录克隆并对比 `pviotti/readeck-flutter`（v0.3.4）与 `shadowfish07/ReadeckAPP`（v0.8.0），并只读参考 `Readeck-ohos`、`readeck-android` 与 `readeck`。
  - 实测 `readeck-flutter` 在 Dart 3.13.3 下 `flutter analyze` 0 警告、直接依赖仅 10 个且结构精简、安全与离线基线完备，确定其为上游基线。

- **阶段 3 — 仓库初始化与分支结构（已完成）**
  - 保留完整上游 Git 历史克隆至 `Readeck-flutter-ohos`，远端命名为 `upstream`，切出独立移植分支 `ohos-port`（基线 `91cf89c` / `v0.3.4`）。

- **阶段 4 — 鸿蒙平台与原生插件适配（已完成，commit `31a247f`）**
  - 运行 `flutter create --platforms=ohos` 生成 Stage 模型工程，配置 `compatibleSdkVersion: 6.1.1(24)`、`deviceTypes: ["phone", "tablet", "2in1"]`、`launchType: singleton`、`readeck://oauth/callback` Deep Link 与 `ohos.want.action.sendData` 系统分享技能。
  - 实现全部 6 个 ArkTS 原生插件：`PathProviderPlugin`、`SecureStoragePlugin`（`@kit.AssetStoreKit`）、`UrlLauncherPlugin`、`AppLinksPlugin`、`TtsPlugin`（`@kit.CoreSpeechKit`）、`SharePlugin`（`@kit.ShareKit`）。
  - 将 `flutter_widget_from_html` 精简替换为 `flutter_widget_from_html_core` + `fwfh_svg` + `fwfh_url_launcher`，消除 47 个多余依赖与 `TargetPlatform.ohos` 冲突。
  - 搭建 `scripts/patch_ohos_sqlite.ps1` + `scripts/ohos/sqlite_build.dart`，使用 OHOS NDK musl 编译 `libsqlite3.so`，首次 Debug HAP 打包成功（12.7s）。

- **阶段 5 — 完整日常功能与鸿蒙体验优化（已完成，commit `630c85d`）**
  - 完成简体中文/英文双语体系、OAuth2 + API Token 双登录、全文搜索/标签/收藏集/排序、离线待同步队列、文章 HTML XSS 消毒、同源鉴权离线图片缓存与点击缩放、阅读排版/护眼主题、阅读进度自动同步、高亮标注与全局高亮页、离线中英文 TTS、默认关闭的隐私 AI 授权开关、手机抽屉与平板双栏自适应布局。
  - 全仓 `flutter analyze --no-pub` 达到 **0 错误、0 警告、0 提示**。

- **阶段 6 — 隔离 Readeck 0.23.6 实测与全链路测试（已完成）**
  - 通过真实 Readeck 0.23.6 测试发现并修复了 `collections` 接口 `labels` 逗号字符串协议差异及回环抓取 500 响应处理。
  - 运行 `python scripts/readeck_integration_test.py`：**18/18 项全部通过（0 失败）**。
  - 完成 `scripts/check_upstream.ps1` 上游同步检测脚本验证。

- **阶段 7 — 最终 HAP 构建、二进制核验与交付文档（已完成）**
  - 完成包含全部阶段 5 功能的 Debug HAP 重构打包（`ohos/entry/build/default/outputs/default/entry-default-unsigned.hap`，144,703,587 B，SHA-256 `f218cd75ed922553f838f3679a1963315d364a7b83fab3ebcfcc2da4b5787cf`，耗时 15.1s）。
  - 完成 `llvm-readelf` ELF 审计：`libs/arm64-v8a/libsqlite3.so` 为纯 AArch64 OpenHarmony musl（仅依赖 `libc.so`，无 `GLIBC`/`fcntl64` 污染，导出符号完整）。
  - 实测并记录 `Flutter 3.47.7-ohos-1.0.0` 本机缓存中 `gen_snapshot`（Kernel 130）与 Dart 3.13.3（Kernel 138）不匹配导致 Release AOT 报错的问题，并修复 `build_ohos.ps1` 杜绝旧产物误判。
  - 交付完整文档：`AGENTS.md`、`PLAN.md`、`PROGRESS.md`、`FEATURES.md`、`DEPENDENCIES.md`、`TEST_REPORT.md`、`KNOWN_ISSUES.md`、`README_OHOS.md`，并清理所有临时目录与崩溃日志。

- **阶段 8 — HUAWEI MatePad Pro 真机联调、Bug 闭环修复与体验打磨（已完成，`0.3.4+2` → `0.3.4+5`）**
  - **修复冷启动安全存储报错 (`f1b266d`, `0.3.4+2`)**：引入 `OhosSecureStorageBridge` 绕过 `flutter_secure_storage` 11.2.0 在 `TargetPlatform.ohos` 抛出的 `UnsupportedError`，加固 `SecureStoragePlugin.ets` 同步异常捕获，补全 `zh-Hans` 区域配置。
  - **修复 OAuth 浏览器回调无法跳回应用 (`ea11039`, `0.3.4+3`)**：通过平板 `hilog` 与 `aa start` 定位并移除 `module.json5` `uris.path` 前导斜杠（`"/callback"` → `"callback"`），补全系统分享无 `scheme` 的 `type` 声明，加固 `AppLinksPlugin.ets` 事件缓冲。
  - **修复滚动掉帧、沉浸式底栏与平板交互细节 (`0.3.4+4`)**：
    - `EntryAbility.ets` + `Index.ets` + `lib/main.dart` 开启鸿蒙真·全屏沉浸式底栏与状态栏；
    - `ArticleScreen` 滚动进度改用 `ValueNotifier<int>`（滚动全程 0 次 `setState`），正文改用 `CustomScrollView` + `RenderMode.sliverList` 惰性渲染并复用 `WidgetFactory`；
    - 平板宽屏 `+` 添加书签按钮移入左侧 `NavigationRail` 顶部，消除对正文与 TTS 停止按钮的遮挡；
    - `HtmlSanitizer` 自动去重与书签标题重复的首个 `<h1>`；
    - TTS 新增「自动（跟随文章）」默认语种（英文文章自动使用 `en-US`）；优化平板设置页 820dp 居中布局与高亮颜色标签本地化。
  - **修复 TTS 停止后幽灵续播竞态 (`0.3.4+5`)**：在 `TtsPlugin.ets`（请求 ID + `stopped` 过滤）与 `ArticleScreen` 双重拦截停止/暂停后的滞后 `onComplete` 回调，实机日志确认停止后彻底静音；同步实测原生 `@kit.ShareKit` 系统分享面板正常拉起。

### 2026-12-15 · 0.3.4+6 Release 真机复核

- 使用项目内 Flutter OHOS 3.50 工具链和现有依赖构建 Release，未签名 HAP 为 29,250,559 字节，含 arm64-v8a/libapp.so、libsqlite3.so。HoKit 重签名页面曾保留旧包，重新选择 27.9 MiB 包签装后，HDC 确认 MatePad Pro 版本码由 5 升至 6。
- 添加书签、新建收藏集、编辑书签、创建标注改由 TextFormField 管理输入生命周期。添加链接拒绝空主机地址，HTTP 错误和保存后的刷新失败不再触发离线入队。
- Dart analyze lib 无错误或警告，有 9 条弃用提示。隔离 Readeck 0.23.6 测试 18/18 通过，含链接创建、正文提取、搜索筛选和删除。
- 真机启动后进入 Unread，点击 +、空地址保存显示校验提示、取消返回，进程保持运行，未查到常见 Flutter 异常。未向个人服务器写测试数据。尚未验证原红屏的全部触发路径、长文滚动帧耗时与真机有效链接提交。启动后一次 PSS 采样为 283621 kB，无同条件旧版基线。

### 2026-12-15 · MatePad Pro 真机补测（0.3.4+6 Release）

- 个人服务器通过平板 + 保存带唯一标识的 RFC 9110，刷新后可打开正文。滚动后列表显示 1% read，刷新保留。按标题和域名核对后左滑删除，刷新后测试标记匹配 0 项。
- 在长文打开时分别进入并取消编辑标题、添加高亮、添加书签。搜索态返回未读页，删除后退出阅读区，PID 16273 未变。未复现红屏。Release 关闭 Debug 断言，不能据此证明原 _dependents.isEmpty 断言在 Debug 中消失。
- **长文滚动未达标**。详见 TEST_REPORT.md 的同机对照。此记录更新上节未覆盖的实测项。
