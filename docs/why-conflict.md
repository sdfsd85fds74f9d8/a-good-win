# 为什么 WinRust 和 PecoFence 会打架

> 本文记录 2026-12-23 在本机（Windows 10 Pro 19045 x64，WinRust v0.8.8，PecoFence 0.5.6）实际排查到的冲突根因与验证过程。

## 1. 现象

- 在 PecoFence 里用 `pecofence-cli fence create` 建了 3 组玻璃栅栏（快照标题 `AI 工具` / `系统工具` / `模拟器与工具箱`），PecoFence 自己认为栅栏都在（`fenceCount` 正常增长，配置里也有 rect）。
- 但桌面上**完全看不到**栅栏。
- `pecofence.log` 每约 2 秒刷一条：

```
WARN pecofence::anchor: no icon host found; falling back to HWND_BOTTOM
```

  —— 意思：找不到可以依附的桌面图标宿主窗口，只能把栅栏窗口压到 Z 序最底（`HWND_BOTTOM`），于是被桌面壁纸/图标层盖住。

## 2. 诊断过程

### 2.1 PecoFence 在找什么宿主

PecoFence 的 `pecofence::anchor` 模块会找 Windows 桌面图标的标准宿主链：

```
桌面宿主顶层窗口 (Progman / WorkerW)
  └─ SHELLDLL_DefView
       └─ SysListView32   ← 桌面图标列表（PecoFence 隐藏它、把栅栏锚在它上面）
```

正常 Windows 桌面上这条链一定存在。

### 2.2 当时枚举到的窗口树

用 `EnumWindows` + `EnumChildWindows` 枚举顶层窗口，结果：

| 窗口 | 可见 | 子窗口 | 归属进程 |
|---|---|---|---|
| `Progman` | True | **`[]`（0 个子窗口，没有 SHELLDLL_DefView）** | `ShellAppRuntime.exe` |

- `Progman` 确实存在，但 `SHELLDLL_DefView` 和 `SysListView32` 根本不在 —— 桌面图标不是由 Explorer 画的。
- `Progman` 的属主 `ShellAppRuntime.exe` 是由 `rs-shell.exe` 拉起来的；`rs-shell.exe` 二进制里能搜到 `ShellAppRuntime` 字符串 —— 这是 **WinRust 的外壳替换链**。

### 2.3 WinRust 侧安装了什么

提权后 `WinRust.exe list`（v0.8.8）：

| 插件 | 状态 | 说明 |
|---|---|---|
| `rust-explorer` | **已安装** | 插件说明：**替换 Windows 资源管理器外壳**（`rs-shell.exe` = 桌面外壳层，`rust-explorer.exe` = 它的桌面叠加层 / overlay） |
| `rust-explorer-app` | 未安装 | 仅文件管理器，不改外壳 |
| `topbar` | 已安装 | 任务栏（PID 独立，且类名 `topbar` 的窗口正常） |
| `rust-search` | 已安装 | 开始菜单搜索 `rs-launcher.exe` |
| `rtaskmgr-win32` / `rust-settings` / `wiztree` / `photoview` / `rust-shortcuts` | 已安装 | 与桌面外壳无关 |

`rust-explorer` 通过计划任务 `rs-overlay` 开机拉起 `rs-shell.exe`，由它接管桌面图标层；Windows 自己的 `explorer.exe` 不再是外壳（`Winlogon\Shell` 虽然仍是 `explorer.exe`，但实际桌面图标宿主被 rs-shell 顶掉），所以不存在 `SHELLDLL_DefView` → PecoFence 永远锚不上。

## 3. 解决

思路：**外壳还给 Windows，WinRust 的工具照用**，即把 `rust-explorer`（替换外壳）换成 `rust-explorer-app`（仅文件管理器）：

```text
WinRust.exe uninstall rust-explorer     →  「rust-explorer 已移除。」
WinRust.exe install rust-explorer-app --yes →  「rust-explorer-app 已安装.」
```

- 卸载 `rust-explorer` 后：`C:\Program Files\rust-explorer\` 被删、计划任务 `rs-overlay` 消失、`rs-shell.exe` / `rust-explorer.exe` / `ShellAppRuntime.exe` 进程退出；`explorer.exe` 自动重建 `Progman` 并带着 `SHELLDLL_DefView → SysListView32`。
- 安装 `rust-explorer-app` 后：安装物为 `C:\Program Files\winrust-files\rs-files.exe`，开始菜单出现「WinRust Explorer.lnk」，带标签页的文件管理器照常可用。
- 重启 PecoFence（杀 `pecofence.exe` / `pecofence-watchdog.exe` / `pecofence-shell.exe` 后重新拉起）：

| 指标 | 冲突时 | 修复后 |
|---|---|---|
| `pecofence.log` | 每 2 秒 `no icon host found; falling back to HWND_BOTTOM` | 出现 `icon host changed ... Progman(...)`，`no icon host` 归零 |
| `pecofence-cli status` | — | `desktopIconsHidden: true`，`pid` 稳定，栅栏 7 个 |
| 桌面图标宿主 | 无 `SHELLDLL_DefView` | `Progman → SHELLDLL_DefView → SysListView32`（列表隐藏） |
| 栅栏 Z 序 | 被压到最底 | `PecoFence.Fence` 等窗口 Z 序高于 `Progman` |

## 4. 验证未受影响

- `topbar`（WinRust 任务栏）仍在跑；
- `rs-launcher`（WinRust 搜索）仍在跑；
- WinRust 其余插件（taskmgr / settings / wiztree / photoview / shortcuts）都在；
- PecoFence 栅栏、真实图标隐藏、图标收纳全部正常；
- 后台其它任务（模型下载流水线、WorkBuddy 等）的进程没有被触碰。

## 5. 为什么不能「两者都要外壳」

PecoFence 的锚定依赖 Windows 标准桌面图标宿主 `SHELLDLL_DefView/SysListView32`，而 `rust-explorer` 的设计就是用自己的方式画桌面图标、不创建这个标准宿主。这不是配置能调和的，只能二选一：

- A. **要 PecoFence 玻璃栅栏** → 用 `rust-explorer-app`（A Good Win `fix`，推荐：WinRust 的其它组件全保留）；
- B. **要 WinRust 外壳** → `A Good Win restore`，此时 PecoFence 栅栏不可见。

想两者全要，只能等原生方案（见 [`docs/roadmap.md`](roadmap.md)：在 WinRust 外壳里自己实现玻璃栅栏层）。

## 6. 兼容模式的副作用与处理：Win+E

切换成 `rust-explorer-app` 之后发现一个新问题：**按 Win+E 打开的是 Windows 资源管理器（explorer.exe），不是 WinRust 的文件管理器**。

- 原因：`rust-explorer` 在装时它是外壳，Win+E 由它自己响应（WinRust 插件说明里也写了「Win+E too」）；兼容模式下外壳换回 `explorer.exe`，Win+E 就归 Windows 资源管理器了。`rust-explorer-app` 只是独立文件管理器 `rs-files.exe`，没有注册 Win+E。
- 处理：A Good Win v0.1.2 的 **Win+E 热键桥**（`AGoodWinHotkey.exe`，`WH_KEYBOARD_LL` 低级钩子）：
  - 只在检测到 `Win+E`（不带 Ctrl/Alt/Shift）时拦截；回调内自行跟踪 LWIN/RWIN 按下/抬起，避免 `GetAsyncKeyState` 异步状态滞后导致误判；吞掉 E 与随后的 Win 键抬起（否则单独松开 Win 会弹开始菜单）；
  - 已有 `RustExplorer` 窗口时先还原并聚焦既有窗口，不再重复新开进程；否则启动 `C:\Program Files\winrust-files\rs-files.exe shell:MyComputerFolder`，窗口标题「此电脑」，和原生 Win+E 行为一致；
  - **不替换外壳**：`Progman → SHELLDLL_DefView → SysListView32` 保持不变，所以 PecoFence 栅栏不受影响；
  - 由 `fix` 按需编译到 `%LOCALAPPDATA%\AGoodWin\AGoodWinHotkey.exe` 并写入 `HKCU\Software\Microsoft\Windows\CurrentVersion\Run\AGoodWinHotkey` 自启；`restore` 会移除它。

实测（本机）：注入 Win+E 后新增顶层窗口只有 `RustExplorer:此电脑`（`rs-files.exe`），explorer 没有新开窗口；随后 `pecofence-cli status` 仍为 `fenceCount: 7`、`desktopIconsHidden: true`。再次触发 Win+E 时聚焦既有窗口，`rs-files` 进程数不再增加。

## 7. 排查中容易混淆、但与本冲突无关的进程/任务

- **`reshell.exe`**：位于 `C:\Program Files\topbar\reshell.exe`，属于 topbar 任务栏插件（同目录还有 `topbar.exe`、`oxid-settings.exe`），计划任务 `reshell` 的动作就是它。它**不是**已卸载的 `rust-explorer` 外壳残留，诊断里不再把它计入「WinRust 外壳进程」；外壳进程只认 `rs-shell.exe` / `rust-explorer.exe`。
- **`ShellAppRuntimeUnelevated_Task`**：动作 `C:\windows\System32\ShellAppRuntime.exe /NoUACCheck`，是 Windows 自带的反提权计划任务（与 `CreateExplorerShellUnelevatedTask` 同类，防止 Explorer/Shell 以高权限运行），不是 WinRust 或 A Good Win 留下的，不应禁用或删除。
- **UIPI 限制**：`WH_KEYBOARD_LL` 是低级钩子，但在中等完整性（普通权限）进程里收不到高完整性（管理员窗口）焦点下的按键；因此当焦点停在管理员窗口时，Win+E 可能不被热键桥拦截。彻底覆盖需要给 exe 打 `UIAccess` 清单、做数字签名并放进受保护目录（`Program Files`），当前 v0.1.x 不具备该条件，列入 roadmap。