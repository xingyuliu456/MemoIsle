# 知屿（MemoIsle）— 纯血鸿蒙 Markdown 知识库

原生纯血鸿蒙（HarmonyOS NEXT / 5.0.2+ ~ 7.0）离线优先 Markdown 知识库客户端，采用 **ArkUI 原生外壳 + 离线 ArkWeb 渲染引擎 + Git 托管平台 REST API 增量同步** 架构。

> 本软件为独立原创项目，兼容通用 Markdown、LaTeX 公式、Mermaid、Callout 与双链语法，不包含第三方商业笔记软件的品牌素材或专有代码。

## 下载与安装

**[下载知屿 v1.2.0 未签名 HAP](https://github.com/xingyuliu456/MemoIsle/releases/download/v1.2.0/MemoIsle-v1.2.0-unsigned.hap)** · [发行说明和 SHA-256 校验值](https://github.com/xingyuliu456/MemoIsle/releases/tag/v1.2.0)

适用于 HarmonyOS 5.0.2（API 14）及以上。安装包需要先签名。首次侧载建议在电脑上操作。

1. 下载上方的 `MemoIsle-v1.2.0-unsigned.hap`。如果从 GitHub Release 进入，请在 **Assets** 中选 `.hap` 文件，`Source code` 压缩包仅供开发使用。
2. 从 [小白调试助手（Auto-Installer）发布页](https://github.com/likuai2010/auto-installer/releases/latest) 下载适合电脑系统的版本。它是第三方调试工具，使用前请阅读[项目说明](https://github.com/likuai2010/auto-installer/)。
3. 在手机上开启开发人员选项和 USB 调试，用数据线连接电脑，在手机上确认调试授权。打开助手，确认它已识别设备。
4. 在助手中选择下载的 `.hap` 文件，按提示完成账号授权、签名和安装。安装完成后，在手机上打开「知屿」。若提示签名过期，可在助手中查看续期选项。

> **升级前请先同步或备份笔记。** 尽量沿用首次安装时的签名证书。若签名不一致导致无法覆盖安装，请先确认备份可用，直接卸载会清除本机仓库和未同步的修改。

## 阅读与导航

- 每个仓库独立记住上次打开的笔记、文件夹展开状态和文件树滚动位置。若上次的笔记已删除，会打开仓库中的第一篇可用笔记。
- 点击正文中的 HTTP 或 HTTPS 链接，由系统选择浏览器或对应应用打开。笔记双链仍在知屿内跳转。
- 关系图谱在缩小时显示概览，放大后显示视野内所有节点的名称。搜索或选中节点仍会高亮相关内容，节点密集时可继续放大。

## 编辑与外观

- 新标签页默认以阅读视图打开。点铅笔进入实时预览，当前段落显示 Markdown 源码，其他段落显示排版结果。可以在编辑器顶部切换到源码模式。
- 在「设置 → 编辑」中分别选择新标签页的默认视图和默认编辑模式。只读仓库始终以阅读视图打开。
- 在「设置 → 外观」中选择主题色，分别调整界面和正文的字体及字号。字体列表取决于设备，缺少的字符会由系统回退显示。「恢复默认外观」保留编辑偏好和仓库设置。

## 仓库与同步

- 点文件树底部的仓库名，打开「管理仓库」。可以新建、切换仓库或修改本机显示名称。改名不会更改 Git 远端。点「可编辑 / 只读」切换权限。删除前要先切到其他仓库，删除只影响本机，未推送的修改也会删除。
- 首次升级会把旧仓库移到 `filesDir/vaults/default/files`，迁移同步清单、配置、令牌和只读偏好，并重建索引。各仓库分别保存文件、索引、同步进度、凭据和文件树展开状态。主题由所有仓库共用。
- 从文件树点击同步按钮，或从右上角菜单进入「Git 同步配置」。粘贴 HTTPS 仓库地址或 `git@主机:组织/仓库.git`。支持 Gitee、GitHub、GitCode 以及 GitLab 子组。其他 HTTPS 主机按自建 GitLab 处理。使用 GitHub API 代理时，代理会收到令牌，请先确认地址可信。更换 API 地址需重新输入令牌。
- 第一次同步前，若只想下载，请先开启当前仓库的只读模式。有同步记录的本地仓库要连接其他远端或分支时，请新建本地仓库，避免混用同步记录。
- 阅读器支持 `![说明](../目录/笔记.md)`、`![](笔记.md#小节)` 和 `![[笔记#小节]]`，点引用标题可跳转到原文。

## 目录结构

- `AppScope/`：应用全局配置（包名 `com.memoisle.harmony`、原创纸墨风图标）
- `entry/`：鸿蒙主模块（ArkTS Stage 模型，API 14+）
  - `ets/pages/`：`Index`（阅读/编辑主界面）、`SearchPage`（全文搜索）、`GraphPage`（全局/局部知识图谱）、`SyncConfigPage`（Git 同步配置）、`SettingsPage`（外观、编辑、同步、索引与存储、关于）
  - `ets/services/`：`VaultManager`（沙箱文件管理）、`LinkParser`（双链与相对链接解析）、`IndexService`（SQLite 全文与图谱索引）、`PdfExportService`（A4 PDF 导出与系统分享）、`AttachmentService`（相册插图到 `./assets`）、`SecretStore`（AssetStoreKit 令牌安全存储）
  - `ets/services/sync/`：`SyncProvider` 抽象接口、Gitee、GitHub、GitCode、GitLab 四个平台的实现、`SyncDiffEngine` 三方差异与冲突状态机、`SyncEngine`
  - `resources/rawfile/renderer/`：由 `web-renderer/` 离线构建生成的渲染静态资源（零外网请求）
- `web-renderer/`：离线 Markdown / KaTeX / Mermaid / Highlight.js / Canvas 2D 力导向图谱构建工程及 Vitest 自动化测试

## 本地开发与构建

### 1. 重建离线渲染引擎（修改 `web-renderer/` 后执行）
```powershell
cd web-renderer
npm ci
npm run typecheck
npm run build
npm test
```

### 2. 在 DevEco Studio 中运行到纯血鸿蒙真机
1. 使用华为开发者联盟官网最新版 **DevEco Studio**（建议安装于 `D:\DevTools\DevEco Studio`，SDK 路径设为 `D:\DevTools\HarmonySDK`）。
2. 用 DevEco Studio 打开本工程根目录。
3. 手机开启「设置 → 关于手机（连续点击版本号 7 次）→ 系统和更新 → 开发人员选项 → USB 调试」，连接电脑并信任设备。
4. 点击 `File → Project Structure → Signing Configs`，登录华为开发者账号并勾选 **Automatically generate signature**。
5. 顶部设备栏选择你的真机，点击 **Run (▶)** 安装运行。
6. 按上方说明配置 Git 同步，先测试连接并确认分支，再保存并同步。
