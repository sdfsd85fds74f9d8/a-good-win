# Changelog

## v0.1.2 — 2026-12-23

兼容加固：修正状态诊断误报、加固热键桥按键判定与安装流程，并避免 Win+E 重复开窗。

- **状态诊断纠错**：`status` 不再把 topbar 插件自带的 `reshell.exe`（`C:\Program Files\topbar\reshell.exe`）误判为已卸载的 WinRust 外壳进程；外壳进程只认 `rs-shell.exe` / `rust-explorer.exe`。
- **热键桥安装加固**：`Install-Hotkey` 停止旧实例后最长等待 2 秒释放单实例 Mutex，再启动新实例，避免新实例因 Mutex 占用直接退出、被误报「已安装但未启动」。
- **按键判定加固**：钩子回调内自行跟踪 LWIN/RWIN 的按下/抬起（`_winDown`），不再只依赖 `GetAsyncKeyState` 的异步状态（低优先级回调下可能滞后），降低误判；Win 键抬起仍一并吞掉，避免开始菜单弹出。
- **焦点聚焦**：已有 `RustExplorer` 窗口时，Win+E 直接还原并聚焦该窗口，不再重复新开 `rs-files.exe` 进程窗口；无既有窗口时才启动 `rs-files.exe shell:MyComputerFolder`。
- **实测**：首次 Win+E 拦截后新增 `RustExplorer:此电脑` 窗口，再次触发聚焦既有窗口；全程无 `CabinetWClass`（系统资源管理器）新窗；PecoFence 保持 7 个栅栏、`desktopIconsHidden=true`。
- **已知限制**（见 `docs/why-conflict.md` / `docs/roadmap.md`）：受 UIPI 限制，普通完整性钩子收不到管理员（高完整性）窗口焦点下的按键；彻底覆盖需 UIAccess 清单 + 数字签名 + 放入 `Program Files`。

## v0.1.1 — 2026-12-23

兼容性补丁：兼容模式下 **Win+E** 重新交给 WinRust 文件管理器，同时不抢桌面外壳、不影响 PecoFence。

- 新增 `tools/hotkey/WinEHotkey.cs`（Win+E 热键桥）：`WH_KEYBOARD_LL` 低级键盘钩子拦截 Win+E，期间连同 Win 键抬起一起吞掉（避免开始菜单弹出），改为启动 `C:\Program Files\winrust-files\rs-files.exe shell:MyComputerFolder`（与 Win+E 原生行为一致，打开「此电脑」）；单实例、`asInvoker` 不需要管理员、日志写到 `%LOCALAPPDATA%\AGoodWin\hotkey.log`。
- `fix` 新增第 5 步：从内嵌源码按需用系统自带 `csc.exe` 编译 `%LOCALAPPDATA%\AGoodWin\AGoodWinHotkey.exe`，写入 `HKCU\...\Run\AGoodWinHotkey` 开机自启并启动。
- `status` 新增「Win+E 热键桥」一行：运行状态 / PID / 是否开机自启；未运行时提示 Win+E 当前由 Windows 资源管理器响应、可运行 `fix` 桥接。
- `restore` 先移除 Win+E 热键桥（停进程 + 删 Run 项），再恢复 WinRust 完整外壳（此时 WinRust 外壳自己接管 Win+E）。
- `AGoodWin.exe` 内嵌热键桥源码（增长到约 24 KB），`build.ps1` 同时产出 `dist/AGoodWinHotkey.exe`；`install.cmd` 流程不变。
- 修复（实测）：模拟 Win+E → 弹出 `RustExplorer:此电脑`（rs-files.exe），未新建 explorer 窗口、开始菜单未弹出，PecoFence 仍为 7 个栅栏且 `desktopIconsHidden=true`。

## v0.1.0 — 2026-12-23

首个版本：A Good Win 兼容桥（原名 RustFence，2026-12-23 更名）。

- `status`：只读诊断 WinRust 组件、PecoFence 运行状态、标准桌面图标宿主（`Progman → SHELLDLL_DefView → SysListView32`），给出冲突 / 兼容结论与退出码。
- `fix`：一键切换到兼容模式 —— 自动提权，卸载 `rust-explorer`，安装 `rust-explorer-app`（仅文件管理器），等待桌面宿主恢复，重启 PecoFence 并复检 `desktopIconsHidden`。
- `restore`：恢复 WinRust 完整外壳（装回 `rust-explorer`）。
- 自动提权：非管理员下运行 `fix` / `restore` 时，自动以管理员身份重新拉起自身并回传输出。
- 非管理员下 `status` 自动退回解析 `C:\ProgramData\plugin-launcher\install.log` 判断插件状态。
- 文档：`docs/why-conflict.md` 冲突根因分析（含日志与窗口树证据）、`docs/roadmap.md` 原生插件方向。
- 示例：`examples/fences-preset.ps1` 用 `pecofence-cli` 批量摆三组玻璃栅栏。
- 单文件 exe：`dist/AGoodWin.exe`（.NET Framework 4.x 启动器，内嵌 gzip 压缩的 AGoodWin.ps1，manifest `requireAdministrator`，默认 `fix`）；根目录 `install.cmd` 一键编译并启动；源码在 `tools/launcher/`。