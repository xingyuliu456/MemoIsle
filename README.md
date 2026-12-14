# 知屿（MemoIsle）— 纯血鸿蒙 Markdown 知识库

原生纯血鸿蒙（HarmonyOS NEXT / 5.0.2+ ~ 7.0）离线优先 Markdown 知识库客户端，采用 **ArkUI 原生外壳 + 离线 ArkWeb 渲染引擎 + Gitee REST API v5 增量同步** 架构。

> 本软件为独立原创项目，兼容通用 Markdown、LaTeX 公式、Mermaid、Callout 与双链语法，不包含第三方商业笔记软件的品牌素材或专有代码。

## 目录结构

- `AppScope/`：应用全局配置（包名 `com.memoisle.harmony`、原创纸墨风图标）
- `entry/`：鸿蒙主模块（ArkTS Stage 模型，API 14+）
  - `ets/pages/`：`Index`（阅读/编辑主界面）、`SearchPage`（全文搜索）、`GraphPage`（全局/局部知识图谱）、`SyncConfigPage`（Gitee 同步配置）、`SettingsPage`（主题与附件清理）
  - `ets/services/`：`VaultManager`（沙箱文件管理）、`LinkParser`（双链与相对链接解析）、`IndexService`（SQLite 全文与图谱索引）、`PdfExportService`（A4 PDF 导出与系统分享）、`AttachmentService`（相册插图到 `./assets`）、`SecretStore`（AssetStoreKit 令牌安全存储）
  - `ets/services/sync/`：`SyncProvider` 抽象接口、`GiteeSyncProvider`、`SyncDiffEngine` 三方差异与冲突状态机、`SyncEngine`
  - `resources/rawfile/renderer/`：由 `web-renderer/` 离线构建生成的渲染静态资源（零外网请求）
- `web-renderer/`：离线 Markdown / KaTeX / Mermaid / Highlight.js / Canvas 2D 力导向图谱构建工程及 Vitest 自动化测试

## 本地开发与构建

### 1. 重建离线渲染引擎（修改 `web-renderer/` 后执行）
```powershell
cd web-renderer
npm install
npm run build
npm test
```

### 2. 在 DevEco Studio 中运行到纯血鸿蒙真机
1. 使用华为开发者联盟官网最新版 **DevEco Studio**（建议安装于 `D:\DevTools\DevEco Studio`，SDK 路径设为 `D:\DevTools\HarmonySDK`）。
2. 用 DevEco Studio 打开本工程根目录。
3. 手机开启「设置 → 关于手机（连续点击版本号 7 次）→ 系统和更新 → 开发人员选项 → USB 调试」，连接电脑并信任设备。
4. 点击 `File → Project Structure → Signing Configs`，登录华为开发者账号并勾选 **Automatically generate signature**。
5. 顶部设备栏选择你的真机，点击 **Run (▶)** 安装运行。
6. 在 App 内点击 **设置 → Gitee 同步配置**，填入仓库地址与 Gitee 私人令牌（仅需勾选 `projects` 权限）即可同步你的知识库。
