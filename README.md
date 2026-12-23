# A Good Win

> **一个 exe 让 Windows 更美观快捷** —— 采用 Rust 重写性能，毛玻璃提供桌面分类等。

**定位**：A Good Win 想让 Windows 桌面既好看又顺手 —— Rust 重写带来的性能、毛玻璃（亚克力）质感的桌面图标分类分组。

**现状（v0.1.2）**：解决 WinRust 外壳与 PecoFence 玻璃栅栏的兼容冲突（兼容桥），并在兼容模式下把 **Win+E** 桥接回 WinRust 文件管理器（已有窗口时直接聚焦，不重复开窗）；原生 Rust 玻璃栅栏插件在 [docs/roadmap.md](docs/roadmap.md) 里规划。

**一句话原理**：WinRust 的 `rust-explorer` 插件会替换 Windows 资源管理器外壳，桌面图标改由 `rs-shell` 自己绘制，标准的桌面图标宿主 `Progman → SHELLDLL_DefView → SysListView32` 消失；PecoFence 找不到可以依附的宿主，玻璃栅栏全部沉到桌面底下（日志里反复报 `no icon host found; falling back to HWND_BOTTOM`）。**A Good Win 负责检测这个冲突，并把 WinRust 切换到「两全其美」的兼容模式。**

（2026-12-23 由 RustFence 更名为 A Good Win。）

## 冲突长什么样

| 软件 | 作用 |
|---|---|
| **WinRust**（v0.8.8 实测） | Rust 写的 Windows 外壳组件套件：`topbar` 任务栏、`rust-explorer` 资源管理器、`rust-search`、`rtaskmgr-win32`、`rust-settings`… 其中 **`rust-explorer` 会替换 Windows 外壳** |
| **PecoFence**（0.5.x） | 开源玻璃栅栏桌面整理工具：把桌面图标收进半透明的玻璃分组（fence） |

两者单独使用都正常，叠在一起就打架：

1. WinRust 装上 `rust-explorer` 后，`rs-shell.exe` / `rust-explorer.exe` 接管桌面，`explorer.exe` 不再是外壳；
2. `Progman` 虽然还在，但它下面**没有** `SHELLDLL_DefView`（`SysListView32` 也不存在）；
3. PecoFence 锚定失败，每 2 秒打一条 `WARN pecofence::anchor: no icon host found; falling back to HWND_BOTTOM`，栅栏窗口被压到最底层 —— 桌面分组「做了但看不见」。

详细诊断过程与证据见 [`docs/why-conflict.md`](docs/why-conflict.md)。

## 兼容模式（A Good Win 做的事）

把 WinRust 的「外壳替换」换成「仅文件管理器」：

| WinRust 组件 | 兼容模式下 | 说明 |
|---|---|---|
| `topbar`（任务栏） | ✅ 保留 | 不受影响，照常运行 |
| `rust-search` / `rtaskmgr-win32` / `rust-settings` / `wiztree` / `photoview` / `rust-shortcuts` | ✅ 保留 | 全部保留 |
| `rust-explorer`（替换 Windows 外壳） | ❌ 卸载 | **冲突根源**，卸载后 explorer.exe 自动回归外壳 |
| `rust-explorer-app`（仅文件管理器） | ✅ 安装 | 开始菜单仍有「WinRust Explorer」，带标签页的文件管理器还在，但不再改外壳 |
| 系统资源管理器 `explorer.exe` | ✅ 回归外壳 | `Progman → SHELLDLL_DefView → SysListView32` 回来，PecoFence 正常锚定、隐藏真实图标、玻璃栅栏置顶显示 |
| **Win+E** 快捷键 | ✅ 桥接回 WinRust | 兼容模式下外壳是 explorer.exe，Win+E 会被 Windows 资源管理器抢走；A Good Win 的热键桥（`AGoodWinHotkey.exe`，`WH_KEYBOARD_LL` 钩子）拦下 Win+E：已有 `RustExplorer` 窗口时直接还原并聚焦，否则启动 `rs-files.exe shell:MyComputerFolder`（打开「此电脑」），不替换外壳，PecoFence 不受影响 |

一句话：**外壳还给 Windows，Win+E 还给 WinRust 文件管理器，WinRust 的工具照用，PecoFence 的玻璃栅栏照看。**

## 下载即用：单文件 exe

其他人拿到仓库后**不用装任何开发环境**：

1. 下载本仓库（Code → Download ZIP，或 `git clone`）；
2. 双击根目录的 **`install.cmd`** —— 首次运行会调用系统自带 .NET Framework 的 `csc.exe`，把 `src\AGoodWin.ps1` 编译打包成 `dist\AGoodWin.exe`（约 1 秒，无需安装任何 SDK），随后以管理员身份启动（UAC 选「是」）；
3. exe 默认执行 `fix`（一键兼容模式），跑完按任意键关窗口。

`AGoodWin.exe` 是 .NET Framework 4.x 单文件 exe（约 26 KB，内嵌 gzip 压缩的 `src\AGoodWin.ps1` 与热键桥源码 `WinEHotkey.cs`），Windows 10/11 自带运行库，无需安装。启动清单 `requireAdministrator`，所以双击会自动请求管理员权限。命令行与脚本一致：

```
AGoodWin.exe              # = fix，一键兼容模式
AGoodWin.exe status       # 只读体检
AGoodWin.exe restore      # 恢复 WinRust 完整外壳
AGoodWin.exe help
加 --nopause 表示结束不等待按键（方便批处理/计划任务）
```

也可以直接把编译好的 `dist\AGoodWin.exe` 单独发给别人用，不需要带其它文件。想自己编译（只需系统自带 .NET Framework 4.x 的 `csc.exe`，不装 SDK）：

```powershell
.\tools\launcher\build.ps1   # 产出 dist\AGoodWin.exe（主程序）与 dist\AGoodWinHotkey.exe（Win+E 热键桥）
```

不想自己编译？仓库自带 GitHub Actions：Actions → **Build AGoodWin.exe** → Run workflow，跑完在 Artifacts 下载 `AGoodWin-exe`（含 `AGoodWin.exe` 与 `AGoodWinHotkey.exe`）；推送 `v*` 标签（如在网页上新建 Release 并创建标签 `v0.1.2`）时会自动把 exe 挂到该 Release 的资产里。

> **Win+E 热键桥**：`fix` 时会从内嵌源码用系统自带 `csc.exe` 把 `AGoodWinHotkey.exe` 按需编译到 `%LOCALAPPDATA%\AGoodWin\AGoodWinHotkey.exe`，并写入当前用户开机自启（`HKCU\...\Run\AGoodWinHotkey`）。它是独立的 `asInvoker` 小程序（约 10 KB，不需要管理员权限），只拦截 Win+E（连同 Win 键抬起一起吞掉，避免开始菜单弹出）；已有 `RustExplorer` 窗口时先聚焦既有窗口，不再重复新开进程。运行日志在 `%LOCALAPPDATA%\AGoodWin\hotkey.log`。

## 快速开始

需要 Windows 10/11 x64、Windows PowerShell 5.1 或 PowerShell 7。

```powershell
# 1. 查看状态（只读诊断，不需要管理员）
.\src\AGoodWin.ps1 status

# 2. 一键切换到兼容模式（会自动弹 UAC 提权，静默模式下无提示）
.\src\AGoodWin.ps1 fix

# 3. 想换回 WinRust 完整外壳时（注意：PecoFence 会再次看不见栅栏）
.\src\AGoodWin.ps1 restore
```

也可以直接双击 `src\AGoodWin.cmd`（不带参数时等价于 `status`，结束后会暂停方便看输出）。

`status` 输出示例（本机实测）：

```
================ A Good Win 状态 ================
WinRust        : 已安装 v0.8.8  (C:\Program Files\WinRust)
WinRust 组件   : rust-search, rtaskmgr-win32, topbar, wiztree, photoview, rust-settings, rust-shortcuts, rust-explorer-app
  -> rust-explorer 未安装（不会抢桌面外壳）
PecoFence      : 运行中 (PID 11956)，栅栏 7 个，真实桌面图标已隐藏
桌面图标宿主   : Progman -> SHELLDLL_DefView -> SysListView32 (hidden)
Win+E 热键桥  : 运行中 (PID 13720)，已设开机自启 -> rs-files.exe
------------------------------------------------
结论: [兼容] WinRust 与 PecoFence 共存，玻璃栅栏正常显示；Win+E -> WinRust 文件管理器。
================================================
```

## 命令

| 命令 | 说明 | 需要管理员 |
|---|---|---|
| `status` | 检测 WinRust 组件 / PecoFence / 桌面图标宿主 / Win+E 热键桥，给出结论（退出码 0 = 正常/兼容，1 = 冲突或异常） | 否 |
| `fix` | 卸载 `rust-explorer` → 安装 `rust-explorer-app` → 等待桌面宿主恢复 → 重启 PecoFence → 安装并启动 Win+E 热键桥 → 复检 | 是（自动提权） |
| `restore` | 移除 Win+E 热键桥 → 恢复 WinRust 完整外壳（装回 `rust-explorer`，移除 `rust-explorer-app`） | 是（自动提权） |
| `help` | 显示用法 | 否 |

`fix` 做的事情：

1. 读 `WinRust.exe list` 插件表，若 `rust-explorer` 在装 → `WinRust.exe uninstall rust-explorer`；
2. 若 `rust-explorer-app` 没装 → `WinRust.exe install rust-explorer-app --yes`；
3. 轮询等待 `Progman` 下重新出现 `SHELLDLL_DefView` / `SysListView32`（正常 1 秒内 explorer.exe 自动回归）；
4. 结束并重启 PecoFence（`pecofence.exe` / watchdog / shell），等 6 秒后用 `pecofence-cli status` 核对 `desktopIconsHidden=true` 和栅栏数量；
5. 若存在 `C:\Program Files\winrust-files\rs-files.exe`：编译（或复用）`%LOCALAPPDATA%\AGoodWin\AGoodWinHotkey.exe`，写入 `HKCU\Software\Microsoft\Windows\CurrentVersion\Run\AGoodWinHotkey` 开机自启并启动 → **Win+E 打开 WinRust 文件管理器「此电脑」**（而不是 Windows 资源管理器）；
6. 打印最终状态。

## 说明与边界

- A Good Win **不包含、不修改** WinRust 或 PecoFence 的任何二进制，只调用它们各自的官方命令行：`WinRust.exe list/install/uninstall` 与 `pecofence-cli`。
- 没有安装 WinRust 时 `fix` 会直接提示「无需处理」，不会碰系统。
- `WinRust.exe` 是 GUI 子系统且要求管理员权限，A Good Win 会自动提权并用输出重定向捕获其 stdout；如果你的 UAC 设置成「提示输入凭据」或「始终提示」，会正常弹窗让你确认。
- WinRust 升级 / 重装后如果它把 `rust-explorer` 又装回来，重新跑一次 `fix` 即可；也可以先跑 `status` 看结论。
- 兼容模式下桌面外壳由 Windows 资源管理器提供，因此 WinRust 的 `rust-explorer` 外壳层功能（自绘桌面、rust-explorer 的桌面布局）不再生效，这是取舍本身。
- 兼容模式下 Win+E 默认会被 Windows 资源管理器接管（因为外壳是 explorer.exe）；热键桥只针对这个键组合，不替换外壳，也不影响 PecoFence 栅栏。如果你更想让 Win+E 打开系统资源管理器：结束 `AGoodWinHotkey.exe` 并删除 Run 里的 `AGoodWinHotkey` 即可（或运行 `restore`）。
- 热键桥不需要管理员权限；若用管理员身份运行 `fix`，它本次会以管理员进程启动，下次登录按 Run 键以普通权限自启。受 Windows UIPI（用户界面权限隔离）限制：普通完整性的低级钩子收不到高完整性（管理员窗口）焦点下的按键，所以当焦点在某个管理员窗口时 Win+E 可能不被拦截；要彻底覆盖需给热键桥打 `UIAccess` 清单、做数字签名并放进 `Program Files`（见 roadmap 待办）。
- 诊断不会把 topbar 插件自带的 `reshell.exe`（`C:\Program Files\topbar\reshell.exe`）误判为已卸载的 WinRust 外壳进程；外壳进程只认 `rs-shell.exe` / `rust-explorer.exe`。系统计划任务 `ShellAppRuntimeUnelevated_Task`（`ShellAppRuntime.exe /NoUACCheck`）是 Windows 自带的反提权任务，本工具不查看、不修改、不禁用它。
- 本工具不会动 `D:\` 下任何东西，也不会碰其它后台任务的进程。

## 目录结构

```
a-good-win/
├─ install.cmd               # 双击即用：首次自动编译出 AGoodWin.exe 并启动
├─ dist/                     # 构建产物（install.cmd / build.ps1 自动生成，不入库）
│  ├─ AGoodWin.exe           # 单文件 exe（~26 KB，内嵌脚本+热键桥源码，requireAdministrator）
│  └─ AGoodWinHotkey.exe     # Win+E 热键桥（~10 KB，asInvoker，fix 也会按需编译到 %LOCALAPPDATA%\AGoodWin）
├─ src/
│  ├─ AGoodWin.ps1          # 主程序（单文件 PowerShell，无外部依赖）
│  └─ AGoodWin.cmd          # 脚本双击入口
├─ tools/launcher/
│  ├─ Launcher.cs            # exe 启动器源码（.NET Framework 4.x）
│  ├─ app.manifest           # 管理员权限清单
│  └─ build.ps1 / build.cmd  # 用系统自带 csc.exe 一键编译出 dist\AGoodWin.exe 与 AGoodWinHotkey.exe
├─ tools/hotkey/
│  └─ WinEHotkey.cs          # Win+E 热键桥源码（WH_KEYBOARD_LL 低级钩子 -> rs-files.exe 此电脑）
├─ examples/
│  └─ fences-preset.ps1      # 示例：用 pecofence-cli 批量摆三组玻璃栅栏
├─ docs/
│  ├─ why-conflict.md        # 冲突根因分析（带日志与窗口树证据）
│  └─ roadmap.md             # 下一步：原生 WinRust 玻璃栅栏插件设计草案
├─ .github/workflows/build-exe.yml  # CI：自动编译 exe 并挂到 Release
├─ CHANGELOG.md
└─ LICENSE                  # MIT
```

## 致谢

- [HuhDept/WinRust](https://github.com/HuhDept/WinRust)（镜像：<https://gitee.com/mirrors/winrust>）—— Rust 重写的 Windows 外壳组件套件
- [DayuanJiang/PecoFence](https://github.com/DayuanJiang/PecoFence)（官网 <https://pecofence.jiang.jp/>）—— 玻璃栅栏桌面整理工具

A Good Win 只是把两者「接住」的胶水，版权归各自上游所有。

## License

[MIT](LICENSE) © 2026 sdfsd85fds74f9d8