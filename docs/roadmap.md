# Roadmap：从「兼容桥」到「原生玻璃栅栏插件」

v0.1.x 的 A Good Win 是一个**兼容桥**：不改任何一方，只通过官方命令行把 WinRust 切到能与 PecoFence 共存的布局。
长期目标：让 WinRust 自己的 Rust 外壳也长出 PecoFence 那样的玻璃栅栏，两者不用再二选一。

## 方向 A：WinRust 原生插件 `a-good-win`

给 WinRust 的插件系统加一个玻璃栅栏层。和现有 `rust-explorer` 的关系类似 `topbar` 之于任务栏：外壳还是 WinRust 的，栅栏也是它自己的。

### 设计草案

**集成点**

- 以 WinRust 插件形式分发：`WinRust.exe install a-good-win --yes`（沿用 `plugin-launcher` 的插件表、`C:\ProgramData\plugin-launcher\` 日志与 `rs-overlay` 计划任务模式）。
- 宿主：`rust-explorer` 的桌面叠加层（`rs-shell.exe --overlay` / `rust-explorer.exe` 桌面层）。栅栏作为同进程或子进程的顶层分层窗口，贴在该桌面层之上；不再依赖 `SHELLDLL_DefView`。

**渲染**

- 玻璃底：DWM `SetWindowCompositionAttribute`(ACCENT_ENABLE_ACRYLICBLURBEHIND) 作为 Win10 回退；Win11 可用 `DwmSetWindowAttribute` + system backdrop (Mica/Acrylic)。
- 圆角、描边、阴影、微透：与 PecoFence 的 `themeStyle: liquidGlass / fluent` 对齐，不追求像素级复刻。

**数据模型**（`%APPDATA%\a-good-win\fences.json`）

```jsonc
{
  "version": 1,
  "fences": [
    {
      "id": "ai-tools",
      "title": "AI 工具",
      "rect": [20, 20, 320, 260],       // 虚拟屏幕物理像素，可跨 DPI
      "monitor": "LEN1152...",
      "collapsed": false,
      "locked": true,
      "autoSort": [                        // 自动收纳规则，第一命中生效
        { "match": "name", "pattern": "*ChatGPT*|*Claude*|*豆包*" },
        { "match": "ext",  "pattern": "lnk,exe" }
      ],
      "items": ["{GUID}", "{GUID}"]
    }
  ]
}
```

- 图标条目复用 WinRust 现有的桌面图标数据（`%APPDATA%\rust-explorer\desktop-icons.txt` / `sort.txt`），不另存一份真相；
- 与 PecoFence 共用一套语义：`fence` = 一组图标 + 一个玻璃矩形；隐藏真实图标层 → 全部交给栅栏画。

**交互（MVP 之后）**

- 把图标拖进/拖出栅栏；栅栏内自由摆放 + 网格对齐
- 右键桌面/栅栏新建、改名、折叠（卷起只留标题条）、删除
- 自动归类：按扩展名 / 名称 / 快捷方式目标 / 最近使用
- 热键 peek（默认 `Ctrl+Alt+Space`）：临时隐藏所有栅栏看壁纸
- 标签页合并（一个栅栏窗口多个页签，对应「AI 工具 / 系统工具 / 模拟器与工具箱」这类分组）
- 导入 / 导出：读取 PecoFence 的 `config.json` 迁移现有栅栏布局

**实现语言**：Rust，与 WinRust 同栈；窗口/图标/计划任务模块尽量复用 WinRust 已有 crate。

### 里程碑

| 阶段 | 内容 | 验收 |
|---|---|---|
| M0（已完成，v0.1.x） | 兼容桥：检测冲突 + 一键切 `rust-explorer-app` + Win+E 热键桥（v0.1.1） | `status` 报兼容、PecoFence 栅栏可见、Win+E 打开 WinRust 文件管理器 |
| M1 | 独立原型窗口：在 `rust-explorer` 桌面上画一个静态玻璃矩形，含 3 个图标 | 图标可点击启动，玻璃效果可见 |
| M2 | 多栅栏 + 拖入/拖出 + 布局持久化 | 重启后布局还原 |
| M3 | 自动归类规则 + 右键菜单 + 折叠/peek | 日常可替代 PecoFence |
| M4 | 打包为 WinRust 插件，`WinRust.exe install a-good-win` 一键装 | 卸载 `rust-explorer-app` 后仅用 WinRust 也能有玻璃分组 |

## 方向 B：向上游提 issue / PR

- **PecoFence 上游**：请求 `pecofence::anchor` 支持「非 Explorer 桌面」的锚定模式（例如探测 `rs-shell` 的桌面层 hwnd 或改成 `SetParent`/`SetWindowPos(HWND_TOPMOST)` 的兜底），让 PecoFence 在 WinRust 外壳下也能挂上去。受限于 WinRust 桌面层不是标准窗口，可行性待测。
- **WinRust 上游**：在 `rust-explorer` 的插件文档里注明「与 PecoFence 等依赖 `SHELLDLL_DefView` 的桌面分组工具冲突，可改用 `rust-explorer-app`」，或在插件列表里把两者标成互斥提示。

## 欢迎参与

issue / PR 都欢迎，尤其需要：

- 在 Win11 24H2 上的 `rust-explorer` 外壳窗口结构实测（本机是 Win10 19045）
- M1 原型的 DWM 亚克力在 Win10 19045 + 120dpi 下的表现
