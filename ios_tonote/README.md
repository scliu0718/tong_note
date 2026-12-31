# 同笔记 · iOS 版（ios_tonote）

基于《设计文档》《功能点文档》《Android 版功能完善度与流程逻辑审计报告》和《同笔记-App端UI设计.html》拆解，并结合 `android_tonote` 的现有实现建立的 iOS 原生工程。

核心目标与 Android / Mac 端保持一致：

- 笔记、任务和附件直接写入用户自己的百度网盘 `/apps/tong_log`；
- 本地离线优先，联网后按篇增量同步；
- 正文继续使用受控 HTML，表格通过 `data-fullwidth` / `data-align` / `data-bg` 承载排版；
- 笔记与任务使用 `rev`、`updatedAt`、`purged`、`contentFormat` 与本地同步游标做三方合并；
- 支持回收站 30 天保留、冲突副本、附件相对路径、设备会话与百度网盘 OAuth。

## 技术栈

- Swift 5.9 / SwiftUI，最低 iOS 17.0
- WKWebView + `contenteditable` 富文本编辑器（与 Android 采用同一套受控 HTML 内核）
- URLSession + CryptoKit（百度网盘 4 MiB 分片上传、MD5 block_list、`filemetas` 下载兜底）
- 单 App target + 单元测试 target，无第三方依赖

## 打开与运行

1. 使用 Xcode 15.4 或更高版本打开 `TongNote.xcodeproj`。
2. 选择 `TongNote` scheme 与任意 iOS 17+ 模拟器或真机。
3. 真机运行前在 Signing & Capabilities 中选择自己的 Development Team；模拟器无需签名。
4. 点击 Run。

命令行示例：

```bash
xcodebuild \
  -project TongNote.xcodeproj \
  -scheme TongNote \
  -destination 'platform=iOS Simulator,name=iPhone 15' \
  build
```

运行单元测试：

```bash
xcodebuild \
  -project TongNote.xcodeproj \
  -scheme TongNote \
  -destination 'platform=iOS Simulator,name=iPhone 15' \
  test
```

> 当前工作环境是 Windows，无法在本机启动 Xcode 编译 iOS 目标；仓库内已完成工程结构、资源、源码和静态一致性校验。首次在 macOS 上打开时请执行上面的 `build` 与 `test` 命令确认签名环境与模拟器版本。

## 无凭证预览（Demo 模式）

百度网盘凭证默认不入库。未配置凭证时，可以在 Xcode 中给 `TongNote` scheme 的 Run 参数添加：

```text
-demo
```

`TongNote.xcscheme` 已预置该参数，默认关闭；在 Edit Scheme → Run → Arguments 中勾选即可。Demo 模式会写入本地示例笔记、任务和设备数据，不发起网络请求，便于直接查看笔记、编辑器、任务、我的、同步、回收站、设备与使用说明页面。

## 配置百度网盘凭证

1. 复制模板：

```bash
cp TongNote/Resources/baidupan.secret.example.json \
   TongNote/Resources/baidupan.secret.json
```

2. 填入百度开放平台应用的 `appKey`、`appSecret`、`appID`。
3. 在百度开放平台把 OAuth 回调地址配置为 `tongnote://oauth/callback`（与 Android / Mac 共用同一套回调 scheme）。
4. 重新构建。工程的 `Copy Baidu Pan Secret` 构建阶段会在文件存在时把它复制进 App bundle。

也可以把 `baidupan.secret.json` 放到 App 的 `Documents` 目录，或通过环境变量 `TONOTE_BAIDUPAN_SECRET_FILE` 指定文件路径。`baidupan.secret.json` 已在 `.gitignore` 中忽略，禁止提交。

## 工程结构

```text
ios_tonote/
├── TongNote.xcodeproj/
├── project.yml                     # XcodeGen 可选重建配置
├── TongNote/
│   ├── App/                        # 入口、根路由、启动同步循环
│   ├── Core/                       # 模型、编解码、本地存储、网盘客户端、同步规则与引擎
│   ├── Stores/                     # Note / Todo / Notebook / Attachment / Avatar 状态
│   ├── UI/                         # 登录、笔记、编辑器、任务、我的、同步、回收站、设备、帮助
│   └── Resources/                  # Info.plist、Assets、离线使用说明、凭证模板
├── TongNoteTests/                  # 同步规则、编解码、跨端 JSON 兼容测试
└── docs/功能拆解与实现对照.md
```

## 页面与功能

| 页面 | 实现要点 |
|---|---|
| 登录 | 百度网盘 OAuth（ASWebAuthenticationSession）、回调校验、token 本机持久化、登录后立即同步 |
| 笔记 | 笔记本 chips、标签筛选、搜索、三种排序、置顶、快同步/快任务卡片、FAB 新建、长按菜单 |
| 编辑器 | 标题、笔记本文档、标签、加粗/斜体/下划线/删除线、段落/标题、引用/代码块、两级列表、颜色、链接、图片、表格；定时与返回自动保存；Markdown 只读保护 |
| 任务 | 待完成/进行中/已完成/已终止四组、逾期高亮、快捷添加、详情编辑、备注图片、计划日期、删除确认 |
| 我的 | 账号卡、头像选择、真实网盘容量、同步入口、设备、回收站、关于与帮助、退出登录 |
| 同步与存储 | 自动同步开关、同步状态、立即同步、云端目录树、账号与安全、重新授权 |
| 二级页面 | 回收站（恢复/彻底删除）、登录设备（查看/下线）、离线使用说明 H5 |

## 数据兼容

- 本地根目录：`Application Support/tonote/`
  - `notes.json`、`todos.json`
  - `note-sync.json`、`todo-sync.json`
  - `device.json`、`baidupan-token.json`
  - `attachments/<noteId>/<uuid>.<ext>`
- 云端目录：`/apps/tong_log/`
  - `notes/<UUID>.json`、`todos/<UUID>.json`
  - `notebooks.json`、`devices/<deviceId>.json`
  - `attachments/<noteId>/<uuid>.<ext>`
- JSON 使用 UTC 整秒 ISO8601；新建 UUID 大写；附件在正文中只保存相对路径。
- 笔记/任务同步严格保留 `SyncRules` 的五态决策：Skip / RememberMtime / UseRemote / Upload / Conflict；任务冲突使用字段级三方合并，无法合并时按 `updatedAt` 决胜。

更完整的文档拆解、Android 对照和已修复审计项见 [功能拆解与实现对照.md](docs/功能拆解与实现对照.md)。

## 已知边界

- iOS 端与 Android 一样，用 WKWebView 承载受控 HTML；桌面端 TextKit 的表格单元格菜单、gutter 拖拽等桌面专属交互未移植到移动端。
- 「扫码授权登录」沿用与 Android 相同的 OAuth 授权入口，未单独实现二维码轮询。
- `avatar.json` 云端同步、回收站彻底删除时同步删除远端 JSON 文件尚未接入；墓碑 `purged=true` 已按跨端契约同步。
- 本机未安装 Xcode / iOS SDK，Swift 代码与 `.xcodeproj` 尚未经过真实 `xcodebuild` 编译；已做资源、plist、工程引用、源码结构和关键算法静态校验。
