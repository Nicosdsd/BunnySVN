# BunnySVN

> `com.bunnylab.BunnySVN` — BunnyLab 出品的极简、轻量 macOS 原生 SVN 客户端（Apple Silicon + Intel 通用版，支持 macOS 14+）。

## 一键安装 / 更新（推荐）

打开终端粘贴下面这一行命令即可自动安装或覆盖更新（自动装进 `/Applications` 并启用 Finder 一级右键菜单，无 Gatekeeper 拦截弹窗）：

```bash
curl -fsSL https://raw.githubusercontent.com/Nicosdsd/BunnySVN/main/install.sh | bash
```

> 需要本机已安装 `svn` 命令行工具，如未安装可运行：`brew install subversion`

## 核心功能

- **Finder 一级右键菜单**：内置轻量原生 Finder Sync 扩展，右键任意文件/文件夹直接出现 `BunnySVN ▸`（Update / Commit / 查看变更 / Revert / 查看日志 / 切换分支 / Cleanup），不后台扫盘、不卡访达。
- **多仓库管理**：侧边栏管理任意数量工作副本（拖拽添加 / 本地选择 / Checkout），自动识别并一键升级旧版 SVN 1.7 工作副本（`svn upgrade`），带变更数角标与一键全部更新。
- **变更与提交**：搜索变更文件、勾选提交（自动 `svn add` 新文件 / `svn delete` 缺失文件）、还原更改、冲突解决，内置 **统一 / 并排** 双模式代码 Diff 查看器。
- **提交历史**：按关键字/作者/版本号搜索历史记录，查看单次提交的改动文件及完整/单文件 Diff。
- **分支切换与子目录同步**：点击顶部工具栏分支名（或 `⌘B`）拉取并搜索服务器 `trunk` / `branches` / `tags` 一键切换；自动检测并同步 `switched` 子目录。
- **内置认证与钥匙串**：本地状态与远程日志完全解耦；远程操作需要认证时自动弹出登录框并安全保存到 macOS 钥匙串。

## 从源码构建

```bash
./build_app.sh
```
