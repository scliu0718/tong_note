# ============================================================================
#  同笔记 Windows —— 代码签名脚本
# ============================================================================
#  用途：给 publish 产物（dist/win-x64）里的 exe / dll 批量做 Authenticode 签名，
#        消除 SmartScreen「未知发布者」红屏，为公开分发 / 上架做准备。
#
#  前置条件：
#    1. Windows SDK 里的 signtool.exe（若无，装 Visual Studio 或 Windows SDK）
#    2. 一张代码签名证书的 .pfx（含私钥）+ 密码；或机器证书存储里已装的证书
#
#  用法（在 windows_tonote 目录下）：
#    .\scripts\sign.ps1                                     # 用默认证书文件/条件签名
#
#  常用参数：
#    -CertPath  "D:\certs\mycode.pfx"     # 证书 .pfx 路径
#    -CertPass  "你的密码"                 # 证书密码（建议配合环境变量 CODESIGN_PASS 走，不写死在命令行）
#    -Thumbprint "A1B2..."                # 改用本机证书存储里的证书（按指纹）
#    -TargetDir "dist\win-x64"            # 产物目录（默认 dist/win-x64）
#    -SkipTimestamp                        # 跳过时间戳（不推荐，证书过期后签名会失效）
#
#  示例（推荐：密码走环境变量，避免出现在命令行历史）：
#    $env:CODESIGN_PASS = "你的密码"
#    .\scripts\sign.ps1 -CertPath "D:\certs\mycode.pfx"
#
#  建议同时运行的顺序：
#    1) publish-windows.sh     生成 dist/win-x64
#    2) sign.ps1               对产物签名
#    3) 再用 Inno Setup 编译 installer.iss 打包安装器（安装器本身也可再签一次）
# ============================================================================

param(
    [string]$CertPath = "",
    [string]$CertPass = "",
    [string]$Thumbprint = "",
    [string]$TargetDir = "..\..\build\win-x64",
    [string]$TimestampUrl = "http://timestamp.digicert.com",
    [switch]$SkipTimestamp
)

$ErrorActionPreference = "Stop"

# ---- 1. 定位 / 解析目标目录 ----
$root = Split-Path -Parent $PSScriptRoot          # scripts 的上一级 = windows_tonote
$target = Join-Path $root $TargetDir
if (-not (Test-Path $target)) {
    Write-Host "[错误] 找不到产物目录：$target" -ForegroundColor Red
    Write-Host "       请先运行 build-release.ps1（或 publish）生成 build/win-x64。" -ForegroundColor Yellow
    exit 1
}

# ---- 2. 定位 signtool.exe ----
$signtool = $null
$known = @(
    "$env:ProgramFiles(x86)\Windows Kits\10\bin\*\x64\signtool.exe",
    "$env:ProgramFiles\Windows Kits\10\bin\*\x64\signtool.exe"
)
foreach ($pattern in $known) {
    $found = Get-Item $pattern -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | Select-Object -First 1
    if ($found) { $signtool = $found.FullName; break }
}
if (-not $signtool) {
    # 兜底：PATH 里找
    $cmd = Get-Command signtool.exe -ErrorAction SilentlyContinue
    if ($cmd) { $signtool = $cmd.Source }
}
if (-not $signtool) {
    Write-Host "[错误] 找不到 signtool.exe。" -ForegroundColor Red
    Write-Host "       请安装 Windows SDK（或 Visual Studio 的“使用 C++ 的桌面开发”工作负载）。" -ForegroundColor Yellow
    exit 1
}
Write-Host "[OK] signtool: $signtool"

# ---- 3. 确定证书来源 ----
$useStore = $false
if ($Thumbprint -ne "") {
    $useStore = $true
} elseif ($CertPath -eq "") {
    # 未指定证书：尝试项目根目录下的默认命名 codesign.pfx
    $defaultCert = Join-Path $root "codesign.pfx"
    if (Test-Path $defaultCert) {
        $CertPath = $defaultCert
    } else {
        Write-Host "[提示] 未提供 -CertPath 或 -Thumbprint。" -ForegroundColor Yellow
        Write-Host "       1) 用证书文件：  .\scripts\sign.ps1 -CertPath <pfx路径> -CertPass <密码>" -ForegroundColor Yellow
        Write-Host "       2) 用机器证书：  .\scripts\sign.ps1 -Thumbprint <指纹>" -ForegroundColor Yellow
        exit 1
    }
}

if (-not $useStore -and $CertPass -eq "") {
    # 密码优先从环境变量取，避免写死
    if ($env:CODESIGN_PASS) { $CertPass = $env:CODESIGN_PASS }
    else {
        Write-Host "[错误] 未提供证书密码。可用 -CertPass 参数，或先设置环境变量 CODESIGN_PASS。" -ForegroundColor Red
        exit 1
    }
}

# ---- 4. 收集要签名的文件 ----
$files = Get-ChildItem -Path $target -Recurse -Include *.exe,*.dll -File
if (-not $files -or $files.Count -eq 0) {
    Write-Host "[错误] 目录里没有可签名的 exe/dll：$target" -ForegroundColor Red
    exit 1
}
Write-Host "[OK] 待签名文件：$($files.Count) 个"

# ---- 5. 逐个签名 ----
$ok = 0
$fail = 0
foreach ($f in $files) {
    $args = @("sign",
        "/fd", "SHA256",
        "/a")                        # 若用商店证书会自动选；下面是显式路径/指纹
    if ($useStore) {
        $args += @("/sha1", $Thumbprint)
    } else {
        $args += @("/f", $CertPath, "/p", $CertPass)
    }
    if (-not $SkipTimestamp) {
        $args += @("/tr", $TimestampUrl, "/td", "SHA256")
    }
    $args += @("`"$($f.FullName)`"")

    & $signtool $args *> $null
    if ($LASTEXITCODE -eq 0) {
        $ok++
    } else {
        $fail++
        Write-Host "[失败] $($f.Name)" -ForegroundColor Red
    }
}

Write-Host ""
Write-Host "签名完成：成功 $ok 个，失败 $fail 个" -ForegroundColor $(if ($fail -eq 0) { "Green" } else { "Yellow" })

# ---- 6. 校验签名（对主 exe）----
$main = Join-Path $target "Tonote.exe"
if (Test-Path $main) {
    Write-Host ""
    Write-Host "=== 校验 Tonote.exe 签名 ==="
    & $signtool verify /pa /v "`"$main`""
}

if ($fail -gt 0) { exit 1 } else { exit 0 }
