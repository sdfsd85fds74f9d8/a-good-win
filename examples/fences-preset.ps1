<#
.SYNOPSIS
    示例：用 pecofence-cli 在桌面左侧一列摆三组玻璃栅栏，并把图标按名字归进去。

.DESCRIPTION
    纯示例脚本，按你自己的桌面图标改 --glob 的模式即可。
    默认只打印命令（不改任何东西）；加 -Apply 才真正执行。

    依赖：PecoFence 已安装并在运行（pecofence-cli.exe 随它一起装）。

.EXAMPLE
    .\fences-preset.ps1            # 只打印将要执行的命令
    .\fences-preset.ps1 -Apply     # 真正创建栅栏并移动图标
#>
[CmdletBinding()]
param(
    [switch]$Apply,
    [string]$Cli = (Join-Path $env:LOCALAPPDATA 'Programs\PecoFence\pecofence-cli.exe')
)

if (-not (Test-Path -LiteralPath $Cli)) {
    Write-Host "找不到 pecofence-cli.exe: $Cli"
    exit 1
}

# 三组栅栏（左列纵向排列，rect 为物理像素 x,y,w,h）
$fences = @(
    @{ Title = 'AI 工具';        Rect = '20,20,320,260';  Globs = @('*ChatGPT*', '*Claude*', '*豆包*', '*Orca*', '*WorkBuddy*') },
    @{ Title = '系统工具';       Rect = '20,300,320,260'; Globs = @('*WinRust*', '*PecoFence*', '*控制面板*', '*设置*') },
    @{ Title = '模拟器与工具箱'; Rect = '20,580,320,200'; Globs = @('*雷电*', '*图吧*') }
)

function Invoke-Cli {
    param([string[]]$CliArgs)
    $shown = 'pecofence-cli ' + ($CliArgs -join ' ')
    if (-not $Apply) {
        Write-Host ('[dry-run] ' + $shown)
        return
    }
    Write-Host ('> ' + $shown)
    & $Cli @CliArgs
    if ($LASTEXITCODE -ne 0) { Write-Host ("  (退出码 $LASTEXITCODE)") }
}

foreach ($f in $fences) {
    # 已存在同名栅栏时 create 会报错，可以先 fence list 确认
    Invoke-Cli -CliArgs @('fence', 'create', '--title', $f.Title, '--rect', $f.Rect)
    foreach ($g in $f.Globs) {
        Invoke-Cli -CliArgs @('item', 'move', '--glob', $g, '--to', $f.Title)
    }
}

if (-not $Apply) {
    Write-Host ''
    Write-Host '以上为 dry-run。确认无误后加 -Apply 执行。'
} else {
    Write-Host ''
    Write-Host '完成。用 `pecofence-cli fence list` 查看结果；不合意可用 `pecofence-cli item move ... --from <栅栏>` 挪回去。'
}
