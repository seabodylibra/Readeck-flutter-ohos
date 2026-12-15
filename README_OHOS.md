# Readeck Flutter for HarmonyOS — 安装、使用与维护说明

[项目首页](README.md) · 简体中文 · [English](README_OHOS_EN.md)

本项目是基于上游 [`pviotti/readeck-flutter`](https://github.com/pviotti/readeck-flutter)（`v0.3.4`，commit `91cf89c`）的 **Flutter for OpenHarmony** 鸿蒙移植版，严格遵循 **GNU GPLv3 (`GPL-3.0-or-later`)** 开源许可。

---

## 1. 环境要求与本地构建

- **Flutter for OpenHarmony SDK**：`0.3.4+6` 实测使用 `3.50.0+ohos-1.4.3`（Dart `3.14.0`）。将 `FLUTTER_OHOS_SDK` 指向 SDK 根目录，或调用构建脚本时传入 `-FlutterSdk`。
- **DevEco Studio / HarmonyOS SDK**：`26.0.0.105`（`compatibleSdkVersion: 6.1.1(24)`），通过环境变量 `DEVECO_STUDIO_HOME` 指定（默认 `D:\DevEco-Studio`）。

一键构建命令（自动完成依赖检查、`sqlite3` OpenHarmony musl 源码编译补丁与 Hvigor HAP 打包）：

```powershell
# 构建 Debug HAP（已在本机验证通过）
pwsh -NoProfile -File scripts\build_ohos.ps1 -Mode debug

# 在配套同版本 AOT gen_snapshot 的 Flutter OHOS SDK 下构建 Release HAP
pwsh -NoProfile -File scripts\build_ohos.ps1 -Mode release
```

构建产物位置：`ohos\entry\build\default\outputs\default\entry-default-unsigned.hap`（配置签名后生成 `entry-default-signed.hap`）。

---

## 2. 签名与安装到鸿蒙设备

未签名 HAP 无法直接安装到 HarmonyOS 真机，请按以下步骤签名并安装：

1. 使用 DevEco Studio 打开本项目的 `ohos/` 目录。
2. 连接已开启「开发者模式」与「USB 调试」的 HarmonyOS 6.1.1 (API 24+) 手机或平板，在设备端同意调试授权，并用 `hdc list targets` 确认设备在线。
3. 打开 **File → Project Structure → Project → Signing Configs**，勾选 **Automatically generate signature**，登录你的华为开发者账号完成自动调试签名（如包名冲突，可在 `ohos/AppScope/app.json5` 修改 `bundleName`）。
   > **注意**：不要把写入了本地签名证书/密码路径的 `ohos/build-profile.json5` 提交到公开仓库。
4. 点击 DevEco Studio 的 **Run** 直接签名安装，或在命令行执行：
   ```powershell
   hdc install -r ohos\entry\build\default\outputs\default\entry-default-signed.hap
   ```

---

## 3. 使用说明

- **连接服务器**：支持 **OAuth 授权登录**（自动跳转系统浏览器授权并通过 `readeck://oauth/callback` 回跳）和 **个人 API 令牌登录**（在 Readeck 网页端「设置 → API 令牌」生成）。输入服务器根地址（支持部署子路径，无需附加 `/api`）。
- **日常阅读与管理**：
  - 手机端通过左上角抽屉切换「未读 / 收藏 / 归档 / 全部」、收藏集、全局高亮与设置；平板 / 折叠屏横屏自动切换为左侧导航栏 + 双栏列表与正文同屏阅读。
  - 点击「+」手动添加链接（手机右下角、宽屏左侧导航栏顶部），断网时自动进入本地待同步队列，恢复联网或点击顶部提示条即可同步；在系统浏览器或其他应用点击「分享 → Readeck」可直接弹出快速收藏框。
  - 阅读页支持字号/行距/5 种阅读背景、滚动进度自动回写同步、高亮标注与笔记、图片点击全屏缩放、鸿蒙离线语音朗读（中文/英文/意大利语）及系统分享。
- **隐私与 AI 说明**：零遥测、零广告；服务器令牌通过鸿蒙 `@kit.AssetStoreKit` 硬件加密资产库保存；第三方 AI 摘要默认关闭，仅在你于「设置 → 第三方 AI 摘要」手动打开授权开关并配置端点与密钥后才会启用。

---

## 4. 自动化测试与上游同步维护

### 4.1 静态分析与隔离服务端集成测试

```powershell
# 全仓静态检查
& "$env:FLUTTER_OHOS_SDK\bin\flutter.bat" analyze --no-pub

# 隔离 Readeck 0.23.6 真实服务端集成回归（含 XSS 安全、同源鉴权、SQLite 离线与全量 API 实测）
python scripts\readeck_integration_test.py
```

### 4.2 上游更新检查与合并流程

本项目保留了完整上游 Git 历史（`upstream` 指向 `https://github.com/pviotti/readeck-flutter.git`，当前基线为 `91cf89c` / `v0.3.4`）：

```powershell
# 在线检查上游是否有新提交（离线检查可加 -Offline）
pwsh -NoProfile -File scripts\check_upstream.ps1

# 合并上游新版本到 ohos-port 分支
git fetch upstream --tags
git checkout ohos-port
git merge upstream/main
```

合并后请按顺序复核：
1. 检查 `pubspec.yaml` 是否引入新的原生插件或变更 `sqlite3` 版本，必要时更新 `DEPENDENCIES.md` 与 `scripts/patch_ohos_sqlite.ps1`；
2. 运行 `flutter analyze --no-pub` 与 `python scripts/readeck_integration_test.py`；
3. 重新运行 `scripts/build_ohos.ps1` 并在真机复核核心流程。
