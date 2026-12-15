# FEATURES.md — 上游功能对照表与完成度核验

本表以选定上游 `pviotti/readeck-flutter`（v0.3.4）全部能力为基线，并对照官方 `readeck-android` 与 `Readeck-ohos` 补齐日常阅读所需核心能力。每一项均标注真实实现状态与验证方式（未实机运行的 UI 交互均明确标注边界，不虚报）。

| 功能模块 | 上游 `readeck-flutter` (v0.3.4) | 本鸿蒙 Flutter 移植版 | 验证状态与证据 |
|---|---|---|---|
| **自建服务器连接与子路径** | 支持（HTTPS + HTTP 明文警告） | **完整保留并增强**（支持子路径归一化、严格 TLS 校验、HTTP 明文警告） | 已通过 Dart 单元测试与隔离 Readeck 0.23.6 实测 |
| **OAuth2 PKCE 登录** | 支持（`readeck://oauth/callback`） | **完整适配鸿蒙**（`module.json5` Deep Link + `AppLinksPlugin.ets` 冷/热启动回跳 + `UrlLauncherPlugin.ets` 外部浏览器） | PKCE / 客户端注册 / 令牌撤销已通过真实 Readeck 0.23.6 实测；系统浏览器回跳待真机签名验证 |
| **个人 API 令牌登录** | 无 | **新增支持**（登录页 OAuth / Token 切换，登录时通过 `GET /api/profile` 校验） | 已通过 `ReadeckApi.getProfile` 实测 |
| **安全凭据存储** | `flutter_secure_storage` (Android Keystore) | **鸿蒙原生 `@kit.AssetStoreKit`**（`SecureStoragePlugin.ets`，`DEVICE_FIRST_UNLOCKED` 硬件加密资产库） | 已通过 ArkTS 编译打包；设备级资产库读写待真机实测 |
| **书签列表（未读/归档/收藏/全部）** | 未读 / 已归档 | **扩展支持 未读 / 收藏 / 归档 / 全部**，带分页加载与阅读进度条 | 已通过 Readeck 0.23.6 列表/分页/筛选实测 |
| **全文搜索、标签筛选、排序** | 无 | **新增支持**（搜索栏、`GET /api/bookmarks/labels` 标签条、最新/最早/标题/阅读时长排序，离线时自动回退本地 SQLite 搜索） | 已通过 Readeck 0.23.6 中文标签/筛选/分页及本地 SQLite 中文检索实测 |
| **收藏集 (Collections)** | 无 | **新增支持**（列表、按集合筛选、新建集合含中文名/标签条件、删除集合，已适配 Readeck 0.23.6 逗号分隔 `labels` 协议） | 已通过真实 Readeck 0.23.6 CRUD 实测 |
| **新增链接 & 离线待同步队列** | 仅 Android Share Activity | **新增应用内添加对话框 + SQLite `pending_bookmark_adds` 离线队列**（断网入队、前景恢复/点击横幅自动回放） | 创建书签已通过 Readeck 0.23.6 实测；SQLite 离线队列已实测 |
| **系统分享菜单接收 & 分享发送** | Android 原生 ShareHandlerActivity | **鸿蒙原生 `@kit.ShareKit` (`SharePlugin.ets`)**：支持接收 `general.hyperlink`/`general.url`/`general.plain-text` 分享链接并自动弹出收藏弹窗，以及调起鸿蒙系统分享面板外发链接 | `SharePlugin.ets` 与 `module.json5` 已通过 Hvigor 编译打包；URL/标题提取逻辑已通过单元测试；跨应用分享菜单待真机实测 |
| **富文本与图片渲染** | `flutter_widget_from_html` | **轻量纯 Flutter `flutter_widget_from_html_core` + `fwfh_svg` + `fwfh_url_launcher`**；渲染前经 `HtmlSanitizer` 剔除 `<script>`/`<iframe>`/`on*`/`javascript:`；自定义图片工厂实现**仅同源附带 `Authorization` 头** + 本地磁盘缓存 + 全屏双指缩放 | HTML 消毒与同源鉴权守卫已通过安全测试；SVG/图片加载打包验证通过 |
| **离线阅读与缓存管理** | SQLite 书签 + 正文缓存 | **完整保留并扩展**：书签、正文、高亮标注、TTS 断点存入 SQLite（OpenHarmony musl 源码编译 `libsqlite3.so`）+ 图片存入本地 `cacheDir`，设置页显示总容量并支持一键清除 | SQLite schema 与离线读写已实测；`libsqlite3.so` musl 链接与导出符号已验证 |
| **阅读排版与护眼主题** | 固定排版 | **新增阅读排版面板**：字号（13–26pt）、行距（1.25–2.2）、5 种阅读背景（跟随/纸白/护眼米黄/深灰/AMOLED 纯黑），持久化保存 | 已通过代码与编译验证 |
| **阅读进度同步** | 仅读取字段，未回写 | **新增滚动进度实时追踪、打开自动恢复位置、2 秒防抖及后台切换自动回写**（`PATCH /api/bookmarks/{id}` `read_progress` + 本地 SQLite 同步） | `PATCH read_progress=68` 读写回验已通过真实 Readeck 0.23.6 实测 |
| **高亮标注与笔记 + 全局高亮视图** | 无 | **新增完整标注支持**：文章内标注列表、新建/删除高亮与笔记（4 色可选）、`SelectionArea` 文本选择、全局高亮页（按颜色/关键词筛选 + 离线缓存回退） | 标注模型、SQLite 离线缓存与 Readeck 0.23.6 标注接口已实测 |
| **文字转语音 (TTS)** | `flutter_tts` (en-US / it-IT) | **鸿蒙原生 `@kit.CoreSpeechKit` (`TtsPlugin.ets`)**：支持**中文 (`zh-CN`)**、英文 (`en-US`)、意大利语 (`it-IT`)，离线分段续播、语速调节（0.4x–2.0x）与底部播控栏 | 文本抽取与中英文分块已实测；`TtsPlugin.ets` 已通过 ArkTS 编译打包；音频播放待真机验证 |
| **AI 摘要（隐私保护）** | 配置后可用 | **默认严格关闭**：设置页新增显式隐私授权开关（默认 `false`），未授权时隐藏入口且拒绝发送正文至任何第三方 | 默认关闭不变量已通过单元测试验证 |
| **深色模式与中文界面** | 浅/深色跟随系统，仅英文 | **完整简体中文 + 英文双语**（跟随系统或手动切换）+ 主题模式（跟随系统 / 浅色 / 深色）+ `flutter_localizations` | 已通过静态分析与 Release 编译 |
| **手机和平板自适应 + 鸿蒙体验** | 仅手机单栏 | **响应式断点布局**：手机采用 `NavigationDrawer` + 推页；平板/折叠屏/2in1（`>=760dp`）采用 `NavigationRail` + 左右双栏阅读；支持 `SafeArea`、返回手势 (`EVENT_BACK_PRESS`)、系统字体缩放、`WidgetsBindingObserver` 生命周期 | `module.json5` 已声明 `phone`/`tablet`/`2in1`，布局逻辑编译验证通过；真机旋转/折叠态待实机检验 |
