<div align="center">
  <img src="ohos/AppScope/resources/base/media/app_icon.png" width="88" alt="Readeck 应用图标">
  <h1>Readeck for HarmonyOS</h1>
  <p>简体中文 · <a href="README_EN.md">English</a></p>
  <p><strong>手机上存下链接，在 MatePad 上接着读。</strong></p>
  <p>
    <a href="https://github.com/seabodylibra/Readeck-flutter-ohos/releases/latest">下载 HAP</a> ·
    <a href="README_OHOS.md">签名与安装</a> ·
    <a href="https://github.com/seabodylibra/Readeck-flutter-ohos/issues">反馈问题</a>
  </p>
</div>

这是面向鸿蒙手机和平板的开源 [Readeck](https://readeck.org/) 第三方客户端。Readeck 是一款可以自己部署的稍后读服务，帮你保存网页正文。用这个客户端连接自己的服务器，就能在鸿蒙设备上整理书签、离线阅读，或让系统把文章读给你听。

> **下载前请确认**　你需要一个可用的 Readeck 账号和服务器地址。当前提供的是 **未签名 HAP**，需要自行签名才能安装。支持 ARM64 设备，最低 HarmonyOS 6.1.1（API 24）。

## 从收藏到读完

- **看到好文章，先存起来。** 复制链接，点「+」保存。可以顺手改标题、加标签，也可以稍后用收藏集整理。
- **在 MatePad 上，书签和正文并排看。** 宽屏左侧保留书签列表，点选文章就能在右侧阅读。切换文章时不用反复返回列表。
- **通勤前打开文章，路上离线读。** 正文和加载过的图片会缓存在本机。联网阅读时，客户端会把阅读进度同步到 Readeck。
- **腾不开手时，换成听文章。** 调用鸿蒙系统朗读，支持中文、英文和意大利语，可调语速。可用语音取决于设备上的语音资源。
- **留下值得回看的段落。** 添加高亮和笔记，在高亮页按颜色或关键词查找。阅读页可以调整字号、行距和背景色。

## 第一次使用

1. 从 [Releases](https://github.com/seabodylibra/Readeck-flutter-ohos/releases/latest) 下载以 `release-unsigned.hap` 结尾的安装包。需要核对文件时，同页提供 `SHA256SUMS.txt`。
2. 使用自己的 HarmonyOS 调试证书签名后安装。想从源码构建，可参考 [DevEco Studio 签名与安装说明](README_OHOS.md)。
3. 填写服务器根地址，例如 `https://read.example.org`，无需加 `/api`。通过浏览器授权登录，或使用 Readeck 个人 API 令牌。
4. 点「+」保存第一篇文章。手机上的按钮在右下角，平板宽屏布局下在左侧导航栏顶部。

## 隐私

无广告、无遥测。登录凭据保存在鸿蒙系统资产库中。第三方 AI 摘要默认关闭，只有主动授权并配置服务后，才会向所选服务发送用于摘要的文章正文。

## 当前体验与反馈

[0.3.4+6](https://github.com/seabodylibra/Readeck-flutter-ohos/releases/tag/v0.3.4-ohos-release-6) 已在 MatePad Pro 上实测保存链接、打开正文、同步进度和删除书签。超长文档滚动仍有卡顿，真机搜索提交后也曾出现列表未更新的情况。详见[测试记录](TEST_REPORT.md)。

欢迎[提交反馈](https://github.com/seabodylibra/Readeck-flutter-ohos/issues)。请附上设备型号、系统版本、客户端版本和复现步骤。遇到排版问题时，公开的示例文章链接很有帮助。请先遮住截图里的私人书签、服务器地址和令牌。

## 开发与致谢

基于 [pviotti/readeck-flutter v0.3.4](https://github.com/pviotti/readeck-flutter/tree/91cf89c3d9ab49cd08594ba1d87131b10a8ba5f4) 移植，使用 Flutter for OpenHarmony 和 ArkTS 接入鸿蒙系统能力。感谢 Readeck 和上游客户端的开发者。本项目按 [GPL-3.0-or-later](LICENSE) 发布。

[鸿蒙构建指南](README_OHOS.md) · [功能对照](FEATURES.md) · [依赖适配](DEPENDENCIES.md) · [上游 Android 开发说明](https://github.com/pviotti/readeck-flutter/blob/91cf89c3d9ab49cd08594ba1d87131b10a8ba5f4/README.md)
