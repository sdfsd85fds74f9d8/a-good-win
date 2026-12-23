<#
.SYNOPSIS
    A Good Win — WinRust 外壳 × PecoFence 玻璃栅栏 兼容工具

.DESCRIPTION
    WinRust 的 rust-explorer 插件会替换 Windows 资源管理器外壳，桌面图标改由
    rs-shell / rust-explorer 自己绘制，Windows 标准的桌面图标宿主
    (Progman -> SHELLDLL_DefView -> SysListView32) 消失，
    PecoFence 找不到可以依附的宿主，玻璃栅栏全部沉到桌面底下（no icon host found）。

    A Good Win 负责检测这一冲突，并把 WinRust 切换到"兼容模式"：
      - 卸载 rust-explorer（外壳替换）
      - 安装 rust-explorer-app（仅文件管理器，不带外壳替换）
      - 安装 Win+E 热键桥：兼容模式下外壳是 explorer.exe，Win+E 会被 Windows 资源管理器
        抢走；热键桥用低级键盘钩子把 Win+E 改为打开 WinRust 的 rs-files.exe（此电脑），
        不替换外壳，因此 PecoFence 玻璃栅栏不受影响
      - 重启 PecoFence，让栅栏重新锚定到标准桌面宿主

    其余 WinRust 组件（topbar 任务栏、rust-search、任务管理器等）保持不变。

.PARAMETER Command
    status  : 只读诊断（默认）
    fix     : 一键切换到兼容模式（需要管理员，脚本会自动提权）
    restore : 恢复 WinRust 完整外壳（rust-explorer），注意会再次与 PecoFence 冲突
    help    : 显示用法

.EXAMPLE
    .\AGoodWin.ps1 status
    .\AGoodWin.ps1 fix
    .\AGoodWin.ps1 restore

.NOTES
    项目地址: https://github.com/sdfsd85fds74f9d8/a-good-win
    许可证  : MIT
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet('status', 'fix', 'restore', 'help')]
    [string]$Command = 'status',

    # 内部使用：已经由父进程提权拉起
    [switch]$Elevated,

    # 内部使用：提权子进程把输出写到该文件
    [string]$LogFile
)

$ErrorActionPreference = 'Stop'

$script:WinRustExe = 'C:\Program Files\WinRust\WinRust.exe'
$script:WinRustDir = 'C:\Program Files\WinRust'
$script:WinRustLog = 'C:\ProgramData\plugin-launcher\install.log'
$script:RsFilesExe = 'C:\Program Files\winrust-files\rs-files.exe'
$script:HotkeyDir = Join-Path $env:LOCALAPPDATA 'AGoodWin'
$script:HotkeyExe = Join-Path $script:HotkeyDir 'AGoodWinHotkey.exe'
$script:HotkeyRunKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$script:HotkeyRunName = 'AGoodWinHotkey'
$script:LogLines = New-Object System.Collections.Generic.List[string]

function Say {
    param([string]$Text = '')
    Write-Host $Text
    $script:LogLines.Add($Text) | Out-Null
}

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $pr = New-Object Security.Principal.WindowsPrincipal($id)
    return $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# 以管理员身份重新拉起自己（WinRust.exe 的命令行要求提权）
function Invoke-SelfElevated {
    $self = $PSCommandPath
    if (-not $self) { $self = $MyInvocation.MyCommand.Path }
    $hostExe = (Get-Process -Id $PID).Path
    $log = Join-Path $env:TEMP ('a-good-win-{0}.log' -f [guid]::NewGuid().ToString('N'))
    $argLine = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Command {1} -Elevated -LogFile "{2}"' -f $self, $Command, $log
    try {
        $p = Start-Process -FilePath $hostExe -Verb RunAs -ArgumentList $argLine -PassThru -Wait
    } catch {
        Say '需要管理员权限才能操作 WinRust 组件，但提权被取消或失败。'
        Say ('  ' + $_.Exception.Message)
        exit 1
    }
    if (Test-Path -LiteralPath $log) {
        Get-Content -LiteralPath $log -Encoding UTF8 -ErrorAction SilentlyContinue | ForEach-Object { Write-Host $_ }
        Remove-Item -LiteralPath $log -Force -ErrorAction SilentlyContinue
    }
    exit $p.ExitCode
}

# ---------------------------------------------------------------------------
# 桌面图标宿主探测（Progman/WorkerW -> SHELLDLL_DefView -> SysListView32）
# ---------------------------------------------------------------------------
if (-not ('AGoodWinProbe' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;

public static class AGoodWinProbe
{
    public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr lParam);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr hWnd, EnumProc cb, IntPtr lParam);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr hWnd, StringBuilder sb, int max);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hWnd);

    static string ClassOf(IntPtr h) { var sb = new StringBuilder(256); GetClassName(h, sb, 256); return sb.ToString(); }

    // 返回 "host=<类名>;defview=<0|1>;listview=<none|hidden|visible>"
    public static string DesktopHost()
    {
        string res = "host=none;defview=0;listview=none";
        EnumWindows((h, l) => {
            string c = ClassOf(h);
            if (c == "Progman" || c == "WorkerW") {
                IntPtr def = IntPtr.Zero;
                EnumChildWindows(h, (ch, l2) => { if (ClassOf(ch) == "SHELLDLL_DefView") { def = ch; return false; } return true; }, IntPtr.Zero);
                if (def != IntPtr.Zero) {
                    IntPtr lv = IntPtr.Zero;
                    EnumChildWindows(def, (ch, l2) => { if (ClassOf(ch) == "SysListView32") { lv = ch; return false; } return true; }, IntPtr.Zero);
                    string lvs = lv == IntPtr.Zero ? "none" : (IsWindowVisible(lv) ? "visible" : "hidden");
                    res = "host=" + c + ";defview=1;listview=" + lvs;
                    return false;
                }
            }
            return true;
        }, IntPtr.Zero);
        return res;
    }
}
'@
}

function Get-DesktopHost {
    $s = [AGoodWinProbe]::DesktopHost()
    $o = @{ Host = 'none'; DefView = $false; ListView = 'none' }
    foreach ($kv in ($s -split ';')) {
        $p = $kv -split '=', 2
        if ($p[0] -eq 'host')     { $o.Host = $p[1] }
        if ($p[0] -eq 'defview')  { $o.DefView = ($p[1] -eq '1') }
        if ($p[0] -eq 'listview') { $o.ListView = $p[1] }
    }
    return $o
}

# ---------------------------------------------------------------------------
# WinRust 相关
# ---------------------------------------------------------------------------
function Get-WinRustInstalled { return (Test-Path -LiteralPath $script:WinRustExe) }

function Get-WinRustVersion {
    $vf = Join-Path $script:WinRustDir 'version.txt'
    if (Test-Path -LiteralPath $vf) {
        return (Get-Content -LiteralPath $vf -ErrorAction SilentlyContinue | Select-Object -First 1)
    }
    return $null
}

# 调用 WinRust.exe 命令行（GUI 子系统，靠重定向拿 stdout）
function Invoke-WinRustCli {
    param([string[]]$CliArgs, [int]$TimeoutSec = 180)
    $tmpOut = [IO.Path]::GetTempFileName()
    $tmpErr = [IO.Path]::GetTempFileName()
    $quoted = @()
    foreach ($a in $CliArgs) {
        if ($a -match '[\s"]') { $quoted += ('"' + ($a -replace '"', '\"') + '"') } else { $quoted += $a }
    }
    $argStr = $quoted -join ' '
    $p = Start-Process -FilePath $script:WinRustExe -ArgumentList $argStr -PassThru -WindowStyle Hidden -RedirectStandardOutput $tmpOut -RedirectStandardError $tmpErr
    $done = $p.WaitForExit($TimeoutSec * 1000)
    if (-not $done) {
        try { $p.Kill() } catch { }
        Remove-Item -LiteralPath $tmpOut, $tmpErr -Force -ErrorAction SilentlyContinue
        return @{ ExitCode = -1; StdOut = ''; StdErr = 'timeout' }
    }
    $so = [string](Get-Content -LiteralPath $tmpOut -Raw -Encoding UTF8 -ErrorAction SilentlyContinue)
    $se = [string](Get-Content -LiteralPath $tmpErr -Raw -Encoding UTF8 -ErrorAction SilentlyContinue)
    Remove-Item -LiteralPath $tmpOut, $tmpErr -Force -ErrorAction SilentlyContinue
    return @{ ExitCode = $p.ExitCode; StdOut = $so; StdErr = $se }
}

function ConvertFrom-PluginList {
    param([string]$Text)
    $list = @()
    foreach ($line in ($Text -split "`r?`n")) {
        $m = [regex]::Match($line, '^([A-Za-z0-9\-]+)\s*(.*)$')
        if ($m.Success) {
            $name = $m.Groups[1].Value
            if ($name -eq 'autoupdate') { continue }
            $state = $m.Groups[2].Value.Trim()
            $installed = ($state -notmatch '未安装|not installed')
            $list += [pscustomobject]@{ Name = $name; State = $state; Installed = $installed }
        }
    }
    return $list
}

function Get-WinRustPluginsFromLog {
    $res = [ordered]@{}
    if (Test-Path -LiteralPath $script:WinRustLog) {
        foreach ($line in (Get-Content -LiteralPath $script:WinRustLog -Encoding UTF8 -ErrorAction SilentlyContinue)) {
            $m = [regex]::Match($line, '^\[\d+\]\s+([A-Za-z0-9\-]+):\s*(.+)$')
            if ($m.Success -and $m.Groups[1].Value -ne 'autoupdate') {
                $res[$m.Groups[1].Value] = $m.Groups[2].Value.Trim()
            }
        }
    }
    $out = @()
    foreach ($k in $res.Keys) {
        $out += [pscustomobject]@{ Name = $k; State = $res[$k]; Installed = ($res[$k] -notmatch '未安装|已移除|not installed') }
    }
    return $out
}

function Get-WinRustPlugins {
    if (-not (Get-WinRustInstalled)) { return @() }
    if (Test-Admin) {
        $cli = Invoke-WinRustCli -CliArgs @('list')
        if ($cli.ExitCode -eq 0 -and $cli.StdOut.Trim()) {
            $parsed = ConvertFrom-PluginList -Text $cli.StdOut
            if ($parsed.Count -gt 0) { return $parsed }
        }
    }
    return (Get-WinRustPluginsFromLog)
}

# ---------------------------------------------------------------------------
# PecoFence 相关
# ---------------------------------------------------------------------------
function Find-PecoFenceDir {
    $cands = @(
        (Join-Path $env:LOCALAPPDATA 'Programs\PecoFence'),
        (Join-Path $env:ProgramFiles 'PecoFence')
    )
    foreach ($d in $cands) {
        if (Test-Path -LiteralPath (Join-Path $d 'pecofence-cli.exe')) { return $d }
    }
    $cmd = Get-Command 'pecofence-cli.exe' -ErrorAction SilentlyContinue
    if ($cmd) { return (Split-Path -Parent $cmd.Source) }
    return $null
}

function Get-PecoStatus {
    $dir = Find-PecoFenceDir
    if (-not $dir) { return $null }
    $cli = Join-Path $dir 'pecofence-cli.exe'
    try {
        $raw = & $cli status --ascii 2>$null
        if (-not $raw) { return $null }
        return ($raw | ConvertFrom-Json)
    } catch { return $null }
}

function Stop-PecoFence {
    foreach ($p in (Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^pecofence' })) {
        Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
    }
}

function Start-PecoFence {
    $dir = Find-PecoFenceDir
    if (-not $dir) { return $false }
    $exe = Join-Path $dir 'pecofence.exe'
    if (-not (Test-Path -LiteralPath $exe)) { return $false }
    Start-Process -FilePath $exe -WorkingDirectory $dir
    return $true
}

# ---------------------------------------------------------------------------
# Win+E 热键桥（AGoodWinHotkey.exe：WH_KEYBOARD_LL 拦截 Win+E -> rs-files.exe 此电脑）
# ---------------------------------------------------------------------------
function Find-Csc {
    $c = Get-ChildItem 'C:\Windows\Microsoft.NET\Framework64' -Directory -ErrorAction SilentlyContinue |
        ForEach-Object { Join-Path $_.FullName 'csc.exe' } |
        Where-Object { Test-Path -LiteralPath $_ } |
        Sort-Object -Descending | Select-Object -First 1
    return $c
}

function Get-HotkeySource {
    $cands = @()
    if ($env:AGOODWIN_HOTKEY_SRC) { $cands += $env:AGOODWIN_HOTKEY_SRC }
    if ($env:AGOODWIN_HOME) {
        $cands += (Join-Path $env:AGOODWIN_HOME 'tools\hotkey\WinEHotkey.cs')
        $cands += (Join-Path $env:AGOODWIN_HOME 'hotkey\WinEHotkey.cs')
    }
    $cands += (Join-Path $PSScriptRoot '..\tools\hotkey\WinEHotkey.cs')
    foreach ($c in $cands) {
        if ($c -and (Test-Path -LiteralPath $c)) { return (Resolve-Path -LiteralPath $c).Path }
    }
    return $null
}

function Get-HotkeyProcs {
    return @(Get-CimInstance Win32_Process -Filter "Name='AGoodWinHotkey.exe'" -ErrorAction SilentlyContinue)
}

function Get-HotkeyAutostart {
    try {
        $v = (Get-ItemProperty -Path $script:HotkeyRunKey -Name $script:HotkeyRunName -ErrorAction SilentlyContinue).$($script:HotkeyRunName)
        return [string]$v
    } catch { return '' }
}

function Install-Hotkey {
    if (-not (Test-Path -LiteralPath $script:RsFilesExe)) {
        Say '  未找到 WinRust 文件管理器（C:\Program Files\winrust-files\rs-files.exe），跳过 Win+E 桥'
        return $false
    }
    $src = Get-HotkeySource
    if (-not $src) {
        Say '  [提示] 找不到热键桥源码 WinEHotkey.cs（请用仓库里的 AGoodWin.exe 或保留 tools\hotkey\ 目录）'
        return $false
    }
    if (-not (Test-Path -LiteralPath $script:HotkeyDir)) {
        New-Item -ItemType Directory -Path $script:HotkeyDir -Force | Out-Null
    }
    $needBuild = $true
    if ((Test-Path -LiteralPath $script:HotkeyExe) -and ((Get-Item -LiteralPath $script:HotkeyExe).LastWriteTime -ge (Get-Item -LiteralPath $src).LastWriteTime)) {
        $needBuild = $false
    }
    if ($needBuild) {
        $csc = Find-Csc
        if (-not $csc) { Say '  [失败] 找不到系统自带的 csc.exe，无法编译热键桥'; return $false }
        Say '  正在用系统自带 csc.exe 编译 Win+E 热键桥 ...'
        & $csc /nologo /target:winexe /platform:anycpu /optimize+ /codepage:65001 ('/out:' + $script:HotkeyExe) $src 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $script:HotkeyExe)) {
            Say ('  [失败] 编译热键桥失败（csc 退出码 ' + $LASTEXITCODE + '）')
            return $false
        }
    }
    try {
        Set-ItemProperty -Path $script:HotkeyRunKey -Name $script:HotkeyRunName -Value ('"' + $script:HotkeyExe + '"') -Type String
    } catch { Say ('  [提示] 写入开机自启失败: ' + $_.Exception.Message) }
    Get-Process -Name 'AGoodWinHotkey' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 300
    Start-Process -FilePath $script:HotkeyExe
    $procs = @()
    for ($i = 0; $i -lt 12; $i++) {
        Start-Sleep -Milliseconds 500
        $procs = @(Get-HotkeyProcs)
        if ($procs.Count -gt 0) { break }
    }
    if ($procs.Count -gt 0) {
        $ids = @()
        foreach ($pr in $procs) { $ids += $pr.ProcessId }
        Say ('  Win+E 热键桥已启动 (PID ' + ($ids -join ',') + ')，已设开机自启')
        Say '  -> Win+E 将打开 WinRust 文件管理器 rs-files.exe（此电脑），桌面外壳仍是 explorer.exe，栅栏不受影响'
        return $true
    }
    Say '  [提示] 热键桥已安装但进程未启动，请稍后重试或查看 %LOCALAPPDATA%\AGoodWin\hotkey.log'
    return $false
}

function Remove-Hotkey {
    $had = $false
    $procs = Get-HotkeyProcs
    foreach ($pr in $procs) {
        $had = $true
        Stop-Process -Id $pr.ProcessId -Force -ErrorAction SilentlyContinue
    }
    $a = Get-HotkeyAutostart
    if ($a) {
        try { Remove-ItemProperty -Path $script:HotkeyRunKey -Name $script:HotkeyRunName -ErrorAction SilentlyContinue; $had = $true } catch { }
    }
    return $had
}

# ---------------------------------------------------------------------------
# 命令实现
# ---------------------------------------------------------------------------
function Show-Usage {
    Say 'A Good Win — WinRust 外壳 × PecoFence 玻璃栅栏 兼容工具'
    Say ''
    Say '用法:'
    Say '  AGoodWin.ps1 status    查看当前状态与结论（默认，只读）'
    Say '  AGoodWin.ps1 fix       一键切换到兼容模式（自动请求管理员权限）'
    Say '  AGoodWin.ps1 restore   恢复 WinRust 完整外壳（rust-explorer）'
    Say '  AGoodWin.ps1 help      显示本帮助'
    Say ''
    Say '兼容模式: 卸载 rust-explorer（外壳替换） + 安装 rust-explorer-app（仅文件管理器）'
    Say '          + Win+E 热键桥（Win+E 打开 WinRust 文件管理器 rs-files.exe，不改外壳）'
    Say '          + 重启 PecoFence'
}

function Show-Status {
    $wrInstalled = Get-WinRustInstalled
    $wrVersion = $null
    if ($wrInstalled) { $wrVersion = Get-WinRustVersion }
    $pecoDir = Find-PecoFenceDir
    $peco = $null
    if ($pecoDir) { $peco = Get-PecoStatus }
    $hostInfo = Get-DesktopHost
    $wrShellProcs = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^(rs-shell|rust-explorer|reshell)\.exe$' })

    $rustExplorerInstalled = $false
    $plugins = @()
    if ($wrInstalled) {
        $plugins = Get-WinRustPlugins
        foreach ($p in $plugins) {
            if ($p.Name -eq 'rust-explorer' -and $p.Installed) { $rustExplorerInstalled = $true }
        }
    }

    Say ''
    Say '================ A Good Win 状态 ================'
    if ($wrInstalled) {
        Say ('WinRust        : 已安装 ' + $wrVersion + '  (' + $script:WinRustDir + ')')
        $names = @()
        foreach ($p in $plugins) { if ($p.Installed) { $names += $p.Name } }
        if ($names.Count -gt 0) { Say ('WinRust 组件   : ' + ($names -join ', ')) }
        if ($rustExplorerInstalled) {
            Say '  -> rust-explorer（替换 Windows 外壳）在装：与 PecoFence 冲突'
        } else {
            Say '  -> rust-explorer 未安装（不会抢桌面外壳）'
        }
    } else {
        Say 'WinRust        : 未安装（可直接使用 PecoFence）'
    }

    if ($pecoDir) {
        if ($peco) {
            $hid = '未隐藏'
            if ($peco.desktopIconsHidden) { $hid = '已隐藏' }
            Say ('PecoFence      : 运行中 (PID ' + $peco.pid + ')，栅栏 ' + $peco.fenceCount + ' 个，真实桌面图标' + $hid)
        } else {
            Say 'PecoFence      : 已安装，但当前没有运行'
        }
    } else {
        Say 'PecoFence      : 未安装'
    }

    if ($hostInfo.DefView) {
        Say ('桌面图标宿主   : ' + $hostInfo.Host + ' -> SHELLDLL_DefView -> SysListView32 (' + $hostInfo.ListView + ')')
    } else {
        Say '桌面图标宿主   : 不存在（Progman 下找不到 SHELLDLL_DefView）'
    }
    if ($wrShellProcs.Count -gt 0) {
        $pn = @()
        foreach ($pp in $wrShellProcs) { $pn += $pp.Name }
        Say ('WinRust 外壳进程: ' + ($pn -join ', ') + ' 正在运行')
    }

    $hkProcs = Get-HotkeyProcs
    $hkAuto = Get-HotkeyAutostart
    $hkIds = @()
    foreach ($pr in $hkProcs) { $hkIds += $pr.ProcessId }
    if ($hkIds.Count -gt 0) {
        $autoTxt = '未设开机自启'
        if ($hkAuto) { $autoTxt = '已设开机自启' }
        Say ('Win+E 热键桥  : 运行中 (PID ' + ($hkIds -join ',') + ')，' + $autoTxt + ' -> rs-files.exe')
    } else {
        Say 'Win+E 热键桥  : 未运行（Win+E 当前由 Windows 资源管理器响应）'
    }

    Say '------------------------------------------------'
    $code = 0
    if ($wrInstalled -and $rustExplorerInstalled) {
        Say '结论: [冲突] WinRust 的 rust-explorer 接管了桌面外壳，'
        Say '      PecoFence 找不到图标宿主，玻璃栅栏会被压到桌面下面看不见。'
        Say '      运行  AGoodWin.ps1 fix  切换到兼容模式。'
        $code = 1
    } elseif (-not $hostInfo.DefView) {
        Say '结论: [异常] 找不到标准桌面图标宿主，PecoFence 无法正常锚定。'
        Say '      可能是其它自定义外壳接管了桌面；请注销重登或重启后再试。'
        $code = 1
    } elseif ($wrInstalled) {
        if ($hkIds.Count -gt 0) {
            Say '结论: [兼容] WinRust 与 PecoFence 共存，玻璃栅栏正常显示；Win+E -> WinRust 文件管理器。'
        } else {
            Say '结论: [兼容] WinRust 外壳组件与 PecoFence 可以共存，玻璃栅栏正常显示。'
            Say '      提示: Win+E 当前打开的是 Windows 资源管理器；运行 fix 可桥接为 WinRust 文件管理器。'
        }
        $code = 0
    } else {
        Say '结论: [正常] 未检测到 WinRust 外壳替换，PecoFence 不受影响。'
        $code = 0
    }
    Say '================================================'
    return $code
}

function Invoke-Fix {
    if (-not (Test-Admin)) { Invoke-SelfElevated }

    if (-not (Get-WinRustInstalled)) {
        Say '未检测到 WinRust，无需任何兼容处理（PecoFence 可直接使用）。'
        return 0
    }

    Say ''
    Say '== 第 1 步：卸载 rust-explorer（外壳替换） =='
    $plugins = Get-WinRustPlugins
    $hasShell = $false
    foreach ($p in $plugins) { if ($p.Name -eq 'rust-explorer' -and $p.Installed) { $hasShell = $true } }
    if ($hasShell) {
        $r = Invoke-WinRustCli -CliArgs @('uninstall', 'rust-explorer')
        Say ('  ' + $r.StdOut.Trim())
        if ($r.ExitCode -ne 0) {
            Say ('  [失败] 卸载 rust-explorer 返回退出码 ' + $r.ExitCode + ' ' + $r.StdErr.Trim())
            return 1
        }
    } else {
        Say '  rust-explorer 未安装（已是兼容状态），跳过'
    }

    Say ''
    Say '== 第 2 步：安装 rust-explorer-app（仅文件管理器，不改外壳） =='
    $plugins = Get-WinRustPlugins
    $hasApp = $false
    foreach ($p in $plugins) { if ($p.Name -eq 'rust-explorer-app' -and $p.Installed) { $hasApp = $true } }
    if (-not $hasApp) {
        $r = Invoke-WinRustCli -CliArgs @('install', 'rust-explorer-app', '--yes')
        Say ('  ' + $r.StdOut.Trim())
        if ($r.ExitCode -ne 0) {
            Say ('  [失败] 安装 rust-explorer-app 返回退出码 ' + $r.ExitCode + ' ' + $r.StdErr.Trim())
            return 1
        }
    } else {
        Say '  rust-explorer-app 已安装，跳过'
    }

    Say ''
    Say '== 第 3 步：等待标准桌面图标宿主恢复 =='
    $h = $null
    $ok = $false
    for ($i = 0; $i -lt 15; $i++) {
        $h = Get-DesktopHost
        if ($h.DefView) { $ok = $true; break }
        Start-Sleep -Seconds 1
    }
    if ($ok) {
        Say ('  桌面图标宿主已就位: ' + $h.Host + ' -> SHELLDLL_DefView -> SysListView32')
    } else {
        Say '  [提示] 尚未检测到 SHELLDLL_DefView：请注销重新登录或重启，之后 PecoFence 会自动就位'
    }

    Say ''
    Say '== 第 4 步：重启 PecoFence =='
    if (-not (Find-PecoFenceDir)) {
        Say '  未安装 PecoFence，跳过'
    } else {
        Stop-PecoFence
        Start-Sleep -Seconds 2
        $started = Start-PecoFence
        Start-Sleep -Seconds 6
        $st = Get-PecoStatus
        if ($st) {
            Say ('  PecoFence 已启动 (PID ' + $st.pid + ')，desktopIconsHidden=' + $st.desktopIconsHidden + '，栅栏 ' + $st.fenceCount + ' 个')
        } elseif ($started) {
            Say '  PecoFence 已拉起，但尚未响应，请稍后查看 status'
        } else {
            Say '  [提示] PecoFence 未能自动启动，请手动打开'
        }
    }

    Say ''
    Say '== 第 5 步：Win+E 热键桥（Win+E 改为打开 WinRust 文件管理器） =='
    Install-Hotkey | Out-Null

    return (Show-Status)
}

function Invoke-Restore {
    if (-not (Test-Admin)) { Invoke-SelfElevated }

    if (-not (Get-WinRustInstalled)) {
        Say '未检测到 WinRust。'
        return 1
    }

    Say ''
    Say '== 移除 Win+E 热键桥 =='
    if (Remove-Hotkey) {
        Say '  已停止热键桥并移除开机自启（WinRust 完整外壳会自己接管 Win+E）'
    } else {
        Say '  热键桥未安装，跳过'
    }

    Say ''
    Say '== 恢复 WinRust 完整外壳（rust-explorer） =='
    $plugins = Get-WinRustPlugins
    $hasShell = $false
    foreach ($p in $plugins) { if ($p.Name -eq 'rust-explorer' -and $p.Installed) { $hasShell = $true } }
    if (-not $hasShell) {
        $r = Invoke-WinRustCli -CliArgs @('install', 'rust-explorer', '--yes')
        Say ('  ' + $r.StdOut.Trim())
        if ($r.ExitCode -ne 0) {
            Say ('  [失败] 安装 rust-explorer 返回退出码 ' + $r.ExitCode + ' ' + $r.StdErr.Trim())
            return 1
        }
    } else {
        Say '  rust-explorer 已在装，跳过'
    }

    $hasApp = $false
    foreach ($p in $plugins) { if ($p.Name -eq 'rust-explorer-app' -and $p.Installed) { $hasApp = $true } }
    if ($hasApp) {
        $r = Invoke-WinRustCli -CliArgs @('uninstall', 'rust-explorer-app')
        Say ('  ' + $r.StdOut.Trim())
    }

    Say ''
    Say '  [注意] rust-explorer 接管外壳后，PecoFence 会再次出现 no icon host found，'
    Say '         玻璃栅栏将不可见。若想让栅栏回来，请重新运行: AGoodWin.ps1 fix'
    Say '  提示: 可能需要注销重新登录或重启，WinRust 外壳才会完全接管。'
    return 0
}

# ---------------------------------------------------------------------------
# 主入口
# ---------------------------------------------------------------------------
$code = 0
try {
    switch ($Command) {
        'status'  { $code = Show-Status }
        'fix'     { $code = Invoke-Fix }
        'restore' { $code = Invoke-Restore }
        'help'    { Show-Usage; $code = 0 }
    }
} catch {
    Say ('[错误] ' + $_.Exception.Message)
    $code = 1
}

if ($LogFile) {
    try { Set-Content -LiteralPath $LogFile -Value $script:LogLines -Encoding UTF8 } catch { }
}
exit $code
