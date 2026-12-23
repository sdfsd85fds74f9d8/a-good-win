# Changelog

## v0.1.0 — 2026-12-23

首个版本：A Good Win 兼容桥（原名 RustFence，2026-12-23 更名）。

- `status`：只读诊断 WinRust 组件、PecoFence 运行状态、标准桌面图标宿主（`Progman → SHELLDLL_DefView → SysListView32`），给出冲突 / 兼容结论与退出码。
- `fix`：一键切换到兼容模式 —— 自动提权，卸载 `rust-explorer`，安装 `rust-explorer-app`（仅文件管理器），等待桌面宿主恢复，重启 PecoFence 并复检 `desktopIconsHidden`。
- `restore`：恢复 WinRust 完整外壳（装回 `rust-explorer`）。
- 自动提权：非管理员下运行 `fix` / `restore` 时，自动以管理员身份重新拉起自身并回传输出。
- 非管理员下 `status` 自动退回解析 `C:\ProgramData\plugin-launcher\install.log` 判断插件状态。
- 文档：`docs/why-conflict.md` 冲突根因分析（含日志与窗口树证据）、`docs/roadmap.md` 原生插件方向。
- 示例：`examples/fences-preset.ps1` 用 `pecofence-cli` 批量摆三组玻璃栅栏。
- 单文件 exe：`dist/AGoodWin.exe`（.NET Framework 4.x 启动器，内嵌 gzip 压缩的 AGoodWin.ps1，manifest `requireAdministrator`，默认 `fix`）；根目录 `install.cmd` 一键还原并启动；源码在 `tools/launcher/`。