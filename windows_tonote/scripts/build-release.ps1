# ============================================================================
#  同笔记 Windows —— 一键发布脚本
# ============================================================================
#  串起三件事：
#    1) publish   —— dotnet publish 生成自包含产物 dist/win-x64
#    2) sign      —— 对产物里的 exe/dll 做 Authenticode 签名
#    3) package   —— 用 Inno Setup 把产物打成安装器 TongNoteSetup.exe（可选）
#
#  用法（在 windows_tonote 目录下）：
#    .\scripts\build-release.ps1
#
#  常用参数：
#    -SkipSign                 # 跳过签名（不满足签名条件时）
#    -SkipPackage              # 跳过打包安装器（没有 Inno Setup 时）
#    -CertPath "D:\certs\mycode.pfx"
#    -CertPass "密码"           # 更推荐：先设 $env:CODESIGN_PASS，不写死在命令行
#    -Thumbprint "A1B2..."     # 改用机器证书存储里的证书
#    -IsccPath "C:\...\ISCC.exe"  # 手动指定 Inno Setup 编译器路径
#
#  结果输出：
#    dist/win-x64/Tonote.exe          —— 免安装运行版
#    dist/TongNoteSetup.exe           —— 安装器（需 Inno Setup）
# ============================================================================

param(
    [switch]$SkipSign,
    [switch]$SkipPackage,
    [string]$CertPath = "",
    [string]$CertPass = "",
    [string]$Thumbprint = "",
    [string]$IsccPath = ""
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)   # = D:\work\tong_note
$root = Split-Path -Parent $PSScriptRoot          # = windows_tonote
# 产物统一输出到仓库根的 ../build 目录（即 D:\work\tong_note\build）
$buildDir = Join-Path $repoRoot "build"
$appDir = Join-Path $buildDir "win-x64"
Set-Location $root

# dotnet 可执行（本机是解压版，优先用绝对路径）
$dotnet = "D:/dev/dotnet/dotnet.exe"
if (-not (Test-Path $dotnet)) {
    $cmd = Get-Command dotnet -ErrorAction SilentlyContinue
    if ($cmd) { $dotnet = $cmd.Source } else {
        Write-Host "[错误] 找不到 dotnet。请确认 D:/dev/dotnet/dotnet.exe 存在。" -ForegroundColor Red
        exit 1
    }
}

Write-Host "==================================================" -ForegroundColor Cyan
Write-Host " 同笔记 Windows 一键发布" -ForegroundColor Cyan
Write-Host "==================================================" -ForegroundColor Cyan

# ---- 步骤 1：publish ----
Write-Host ""
Write-Host "[1/3] dotnet publish（自包含 win-x64，Release）..." -ForegroundColor Cyan
New-Item -ItemType Directory -Force -Path $appDir | Out-Null
& $dotnet publish src/Tonote.App/Tonote.App.csproj `
    -c Release `
    -r win-x64 `
    --self-contained true `
    -o $appDir
if ($LASTEXITCODE -ne 0) { Write-Host "[错误] publish 失败。" -ForegroundColor Red; exit 1 }
$mainExe = Join-Path $appDir "Tonote.exe"
if (-not (Test-Path $mainExe)) {
    Write-Host "[错误] 未生成 Tonote.exe。" -ForegroundColor Red; exit 1
}
Write-Host "[OK] 产物已生成：$appDir\Tonote.exe"

# WebView2 Bootstrapper：干净机器补装运行时用（若已下载则一起放进产物）
$bootstrapper = Join-Path $repoRoot "build_tools\WebView2Bootstrapper.exe"
if (Test-Path $bootstrapper) {
    Copy-Item $bootstrapper -Destination (Join-Path $appDir "WebView2Bootstrapper.exe") -Force
    Write-Host "[OK] 已附带 WebView2Bootstrapper.exe"
} else {
    Write-Host "[提示] 未找到 WebView2Bootstrapper.exe（$bootstrapper），产物不含运行时补装器。" -ForegroundColor Yellow
    Write-Host "       编辑器在无 WebView2 Runtime 的机器上会退回纯文本，可稍后手动放一个进产物目录。" -ForegroundColor Yellow
}

# ---- 步骤 2：sign（可选） ----
if (-not $SkipSign) {
    Write-Host ""
    Write-Host "[2/3] 代码签名..." -ForegroundColor Cyan
    $signArgs = @("-File", (Join-Path $PSScriptRoot "sign.ps1"))
    $signArgs += @("-TargetDir", $appDir)
    if ($CertPath)   { $signArgs += @("-CertPath", $CertPath) }
    if ($CertPass)   { $signArgs += @("-CertPass", $CertPass) }
    if ($Thumbprint) { $signArgs += @("-Thumbprint", $Thumbprint) }
    & powershell -NoProfile -ExecutionPolicy Bypass @signArgs
    if ($LASTEXITCODE -ne 0) {
        Write-Host "[警告] 签名未通过，继续打包（最终产物未签名）。" -ForegroundColor Yellow
    } else {
        Write-Host "[OK] 签名完成。"
    }
} else {
    Write-Host ""
    Write-Host "[2/3] 跳过签名（-SkipSign）。" -ForegroundColor Yellow
}

# ---- 步骤 3：package（可选，需 Inno Setup） ----
if (-not $SkipPackage) {
    Write-Host ""
    Write-Host "[3/3] 打包安装器（Inno Setup）..." -ForegroundColor Cyan

    # 定位 ISCC.exe
    $iscc = ""
    if ($IsccPath -and (Test-Path $IsccPath)) { $iscc = $IsccPath }
    else {
        $candidates = @(
            "$env:ProgramFiles(x86)\Inno Setup 6\ISCC.exe",
            "$env:ProgramFiles\Inno Setup 6\ISCC.exe"
        )
        foreach ($c in $candidates) {
            if (Test-Path $c) { $iscc = $c; break }
        }
    }
    if ($iscc -eq "") {
        Write-Host "[跳过] 未找到 Inno Setup（ISCC.exe）。" -ForegroundColor Yellow
        Write-Host "       免安装版已可用：$appDir\Tonote.exe" -ForegroundColor Yellow
        Write-Host "       要打安装器，请先安装 Inno Setup（安装包在 $repoRoot\build_tools\innosetup-6.7.4.exe），" -ForegroundColor Yellow
        Write-Host "       再重跑本脚本，或用 -IsccPath 指定 ISCC.exe 路径。" -ForegroundColor Yellow
    } else {
        # 先确保 installer.iss 随包存在（publish-windows.sh 里有这步，这里补上以防手动 publish）
        $iss = Join-Path $root "scripts\installer.iss"
        $outDir = $buildDir
        & $iscc "/O$outDir" $iss
        if ($LASTEXITCODE -eq 0) {
            Write-Host "[OK] 安装器已生成：$buildDir\TongNoteSetup.exe"
        } else {
            Write-Host "[警告] Inno Setup 编译失败，免安装版仍可用。" -ForegroundColor Yellow
        }
    }
} else {
    Write-Host ""
    Write-Host "[3/3] 跳过打包（-SkipPackage）。" -ForegroundColor Yellow
}

Write-Host ""
Write-Host "==================================================" -ForegroundColor Cyan
Write-Host " 完成。产物：$appDir\Tonote.exe" -ForegroundColor Green
if (-not $SkipPackage -and (Test-Path (Join-Path $buildDir "TongNoteSetup.exe"))) {
    Write-Host "          $buildDir\TongNoteSetup.exe" -ForegroundColor Green
}
Write-Host "==================================================" -ForegroundColor Cyan
