# 构建 dist\AGoodWin.exe（单文件 exe，内嵌 gzip 压缩的 src\AGoodWin.ps1）
# 只依赖系统自带的 .NET Framework 4.x 的 csc.exe，无需安装任何 SDK。
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)   # 仓库根目录
$srcPs1 = Join-Path $root 'src\AGoodWin.ps1'
$srcHotkey = Join-Path $root 'tools\hotkey\WinEHotkey.cs'
$here = $PSScriptRoot

$csc = Get-ChildItem 'C:\Windows\Microsoft.NET\Framework64' -Directory -ErrorAction SilentlyContinue |
    ForEach-Object { Join-Path $_.FullName 'csc.exe' } |
    Where-Object { Test-Path -LiteralPath $_ } |
    Sort-Object -Descending | Select-Object -First 1
if (-not $csc) { throw '找不到 .NET Framework 4 的 csc.exe' }

# 1. gzip 压缩脚本
$gz = Join-Path $env:TEMP ('AGoodWin-' + [guid]::NewGuid().ToString('N') + '.ps1.gz')
$in = [IO.File]::OpenRead($srcPs1)
$out = [IO.File]::Create($gz)
$gzs = New-Object System.IO.Compression.GZipStream($out, [System.IO.Compression.CompressionMode]::Compress)
$in.CopyTo($gzs)
$gzs.Dispose(); $out.Dispose(); $in.Dispose()

# 2. 编译
$dist = Join-Path $root 'dist'
if (-not (Test-Path -LiteralPath $dist)) { New-Item -ItemType Directory -Path $dist | Out-Null }
$exe = Join-Path $dist 'AGoodWin.exe'

& $csc /nologo /target:exe /platform:anycpu /optimize+ /codepage:65001 `
    "/win32manifest:$here\app.manifest" `
    "/resource:$gz,AGoodWin.ps1.gz" `
    "/resource:$srcHotkey,WinEHotkey.cs" `
    "/out:$exe" "$here\Launcher.cs"
if ($LASTEXITCODE -ne 0) { throw "csc 编译失败，退出码 $LASTEXITCODE" }

Remove-Item -LiteralPath $gz -Force -ErrorAction SilentlyContinue
Write-Host ("已生成: {0}  ({1:N0} 字节)" -f $exe, (Get-Item -LiteralPath $exe).Length)

# 3. 顺手编译独立的 Win+E 热键桥（fix 时也会从内嵌源码按需编译到 %LOCALAPPDATA%\AGoodWin）
$hkExe = Join-Path $dist 'AGoodWinHotkey.exe'
& $csc /nologo /target:winexe /platform:anycpu /optimize+ /codepage:65001 "/out:$hkExe" $srcHotkey
if ($LASTEXITCODE -ne 0) { throw "csc 编译热键桥失败，退出码 $LASTEXITCODE" }
Write-Host ("已生成: {0}  ({1:N0} 字节)" -f $hkExe, (Get-Item -LiteralPath $hkExe).Length)
