# AGENTS.md — Readeck Flutter for HarmonyOS

## 项目概览

本项目是 [Readeck](https://readeck.org/) 的 **Flutter for OpenHarmony** 客户端移植工程，基于上游 [`pviotti/readeck-flutter`](https://github.com/pviotti/readeck-flutter)（`v0.3.4`，commit `91cf89c`，许可证 **GPL-3.0-or-later**），采用独立 `ohos/` 平台模块与 `lib/ohos/` 桥接层实现鸿蒙原生能力接入，**不破坏 Android/Linux 等原有平台构建**，亦不触碰同目录下独立 ArkTS 项目 `Readeck-ohos`。

## 核心规范与红线

1. **许可证合规**：保留上游 `LICENSE`（GNU GPLv3），所有新增 Dart / ArkTS / PowerShell / Python 源码文件顶部标注 `// SPDX-License-Identifier: GPL-3.0-or-later` 或 `# SPDX-License-Identifier: GPL-3.0-or-later`。
2. **安全与隐私**：
   - 严禁任何遥测、广告或未经授权的第三方数据上报。
   - 凭据使用鸿蒙 `@kit.AssetStoreKit` 硬件加密资产库保存（`SecureStoragePlugin.ets`），禁止明文写入偏好或日志。
   - AI 摘要等功能默认关闭，必须经用户显式授权开关确认后方可向第三方端点发送正文。
   - 文章富文本渲染屏蔽 `<script>`、`<iframe>` 及 `javascript:` 链接，仅对同源 Readeck 服务器附带 `Authorization` 头。
3. **跨平台隔离与低维护成本**：
   - 鸿蒙原生 ArkTS 插件隔离在 `ohos/entry/src/main/ets/plugins/`。
   - 鸿蒙 Dart 桥接与共享工具隔离在 `lib/ohos/`，使用 `Platform.operatingSystem == 'ohos'` 或 `defaultTargetPlatform.name == 'ohos'` 判断平台，保证在标准上游 Flutter 与 `flutter-ohos` 上均可编译。
   - 保留 `upstream` Git 远端（指向 `https://github.com/pviotti/readeck-flutter.git`），工作分支为 `ohos-port`。
4. **未授权不推送**：未经用户明确授权，不执行 `git push`、创建 PR 或公开发布。

## 工具链与常用命令

- **Flutter for OpenHarmony SDK**：默认使用 `FLUTTER_OHOS_SDK`（本机默认 `D:\Projects\HarmonyOS-Dev\flclashohos\.dart_tool\toolchains\flutter-ohos`，`Flutter 3.47.7-ohos-1.0.0` / `Dart 3.13.3`）。
- **HarmonyOS SDK / DevEco Studio**：默认 `DEVECO_STUDIO_HOME`（本机默认 `D:\DevEco-Studio`，SDK `26.0.0.105`，`compatibleSdkVersion: 6.1.1(24)`）。
- **构建 HAP**：
  ```powershell
  pwsh -NoProfile -File scripts\build_ohos.ps1 -Mode release
  pwsh -NoProfile -File scripts\build_ohos.ps1 -Mode debug
  ```
- **静态检查**：
  ```powershell
  & "$env:FLUTTER_OHOS_SDK\bin\flutter.bat" analyze --no-pub
  ```
- **隔离 Readeck 测试服务器与集成回归**：
  ```powershell
  python scripts\readeck_integration_test.py
  ```
- **上游同步检查**：
  ```powershell
  pwsh -NoProfile -File scripts\check_upstream.ps1
  ```

## 维护文档索引

- `PLAN.md`：上游选型分析、架构设计与实施计划
- `PROGRESS.md`：分阶段开发进度与实测里程碑
- `FEATURES.md`：上游功能对照表与完成度核验
- `DEPENDENCIES.md`：全部插件兼容性清单与适配策略
- `TEST_REPORT.md`：单元测试、集成测试、安全测试与构建产物核验报告
- `KNOWN_ISSUES.md`：已知限制、环境边界与后续改进项
