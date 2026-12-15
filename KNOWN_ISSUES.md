# KNOWN_ISSUES.md — 已知问题、环境边界与后续改进项

## 1. 当前验证边界（如实披露）

1. **分发产物为未签名 Debug HAP（已通过本地 HoKit 重签完成真机全链路验证）**：
   - 仓库内不保存私人签名证书，`ohos/build-profile.json5` 的 `signingConfigs` 默认为空，构建与 GitHub Pre-release 产物为未签名 Debug HAP（`entry-default-unsigned.hap`）。
   - 已在 **HUAWEI MatePad Pro（HarmonyOS 7.0.0.111 / API 26）** 通过 HoKit 重签侧载完成全部核心能力实机验证：冷启动 `@kit.AssetStoreKit` 会话持久化、OAuth2 PKCE 浏览器回跳、musl `libsqlite3.so` 离线缓存、平板双栏与沉浸式底栏、自动语种 `@kit.CoreSpeechKit` 离线朗读与停止控制、原生 `@kit.ShareKit` 系统分享面板。
   - **仍待补充的真机场景**：手机竖屏小屏形态实机验证，以及从第三方鸿蒙应用经系统分享菜单反向投递 URL 到 Readeck 的冷/热启动实测。

2. **Flutter for OpenHarmony Fork 的主机测试与 Release AOT 快照版本不匹配**：
   - 本机复用的 `Flutter 3.47.7-ohos-1.0.0`（`atomgit.com/oh-flutter/flutter_flutter`）工具链中，Dart SDK 为 `3.13.3`（Kernel 格式 `138`），而缓存的引擎工具（`flutter_tester`、`ohos-arm64-release/gen_snapshot.exe` 与 `const_finder`）来自引擎 `deb287481e`（期望 Kernel 格式 `130`）。
   - 这导致：
     - 主机 `flutter test` 报 `Invalid SDK hash`；
     - `flutter build hap --release` 在 `ohos_aot_release_ohos-arm64` 阶段报 `Invalid kernel binary format version (expected 130, found 138)`；
     - `flutter build hap --debug`（JIT 模式，与 `flclashohos` 一致）可完整打包出可运行的 `entry-default-unsigned.hap`。
   - 规避与解决路径：测试已通过本机 Dart `3.13.3` 独立运行 `scripts/run_dart_verification.dart`（18/18 通过）并保留标准 `test/services/ohos_port_test.dart`；待升级到 Dart SDK 与 `ohos-arm64-release` 引擎 Kernel 版本一致的 Flutter for OpenHarmony 正式发布版后，直接执行 `pwsh -File scripts\build_ohos.ps1 -Mode release` 即可产出精简体积的 Release AOT HAP。

3. **SQLite 3.5.2 补丁作用于本地 Pub 缓存**：
   - `scripts/patch_ohos_sqlite.ps1` 会在本地 pub cache 的 `sqlite3-3.5.2/hook/` 注入 `ohos.dart` 与校验后的 SQLite 3.53.4 amalgamation 源码，以替代会拉取 glibc 二进制的上游预编译下载。
   - 若执行 `flutter pub cache repair` 或升级 `sqlite3` 小版本，需重新运行 `scripts/build_ohos.ps1`（内部会自动重新应用该补丁）。

## 2. 功能细节与后续优化空间

1. **正文选区精确 CSS 选择器高亮**：
   - 当前支持在文章中通过「添加高亮 / 笔记」或选区复制创建 Readeck 标注并在底部标注列表与全局高亮页查看/管理，但 `flutter_widget_from_html_core` 作为纯 Flutter Widget 树不提供 DOM Range CSS 选择器反算，因此跨端网页高亮精确定位偏移使用简化选择器；若未来需要与 Web 端像素级对齐的选区标注，可评估按需引入轻量化选区映射或仅在标注模式下增强段落索引映射。
2. **后台定时增量同步**：
   - 为降低后台功耗与权限请求，当前未注册后台常驻 ExtensionAbility，同步在应用启动、切回前景（`AppLifecycleState.resumed`）与下拉刷新时执行。
3. **离线批量预缓存策略**：
   - 当前在打开文章时自动缓存正文、图片与标注；后续可在设置页增加「一键缓存最近 N 篇未读文章（仅 Wi-Fi）」选项。
4. **应用图标与包名**：
   - 当前包名为 `org.readeck.flutter.readeck`，正式上架 AppGallery Connect 前需在 `ohos/AppScope/app.json5` 修改为开发者账号下登记的正式 `bundleName`。
