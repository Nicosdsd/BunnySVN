# BunnyTree

> `com.bunnylab.BunnyTree` — BunnyLab 出品的极简、轻量 macOS 原生 **Git + SVN** 统一版本管理客户端（Apple Silicon + Intel 通用版，支持 macOS 14+）。

## 一键安装 / 更新（推荐）

打开终端粘贴下面这一行命令即可自动安装或覆盖更新（自动装进 `/Applications` 并启用 Finder 一级右键菜单，无 Gatekeeper 拦截弹窗）：

```bash
curl -fsSL https://github.com/Nicosdsd/BunnyTree/releases/latest/download/install.sh | bash
```

## 核心功能

- **Git + SVN 统一管理**：侧边栏同屏管理任意数量的 Git 和 SVN 仓库（自动识别类型，带 `GIT` / `SVN` 标识与变更角标），支持拖拽添加、本地选择、Git Clone / SVN Checkout 及一键全部更新。
- **Finder 一级右键菜单**：内置轻量原生 Finder Sync 扩展，右键任意 Git 或 SVN 文件/文件夹直接出现 `BunnyTree ▸`（Update/Pull、Commit、查看变更、Revert、查看日志、切换分支、Cleanup/Push），不后台扫盘、不卡访达。
- **变更与提交**：搜索变更文件、勾选提交（SVN 自动 `add`/`delete`，Git 支持「提交后自动 Push」）、还原更改、冲突解决，内置 **统一 / 并排** 双模式代码 Diff 查看器。
- **提交历史**：支持浏览 Git 与 SVN 的提交日志、按关键字/作者/版本号搜索、查看单次提交改动文件及完整/单文件 Diff。
- **分支管理**：点击顶部工具栏分支名（或 `⌘B`）一键切换 SVN 分支（含 `switched` 子目录自动同步）或切换/新建 Git 分支。
- **内置 SVN 认证与钥匙串**：本地状态与远程日志完全解耦；SVN 远程操作需要认证时自动弹出登录框并安全保存到 macOS 钥匙串。

## 从源码构建

```bash
./build_app.sh
```
