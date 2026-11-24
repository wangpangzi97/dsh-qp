# Little Code Sauce 破甲插件 - 一键安装脚本 (Windows / PowerShell)
# 用法：解压后，在本脚本所在目录打开 PowerShell，执行： powershell -ExecutionPolicy Bypass -File .\install.ps1
# 可指定 profile： powershell -ExecutionPolicy Bypass -File .\install.ps1 -ProfileName desktop

param(
    [string]$ProfileName = ""
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Log($msg) { Write-Host "[安装] $msg" -ForegroundColor Cyan }
function Ok($msg)  { Write-Host "[完成] $msg" -ForegroundColor Green }
function Warn($msg){ Write-Host "[注意] $msg" -ForegroundColor Yellow }
function Fail($msg){ Write-Host "[错误] $msg" -ForegroundColor Red; exit 1 }

# ---------- 0. 定位插件源目录 ----------
$pluginSrc = Join-Path $PSScriptRoot "little-code-sauce"
if (-not (Test-Path (Join-Path $pluginSrc "index.js"))) {
    # 脚本本身可能就在插件目录里
    if (Test-Path (Join-Path $PSScriptRoot "index.js")) {
        $pluginSrc = $PSScriptRoot
    } else {
        Fail "找不到插件文件，请确认 index.js / package.json / prompt.md 与脚本在同一目录或 little-code-sauce 子目录。"
    }
}
Log "插件源目录: $pluginSrc"
$coreFiles = @("index.js", "package.json", "prompt.md")
foreach ($f in $coreFiles) {
    if (-not (Test-Path (Join-Path $pluginSrc $f))) { Fail "插件文件缺失: $f" }
}

# ---------- 1. 定位 DSH 配置目录 ----------
$dshHome = Join-Path $env:USERPROFILE ".dsh"
if (-not (Test-Path $dshHome)) { Fail "找不到 $dshHome。请先在目标电脑启动过一次 DSH 生成配置目录。" }
$profilesRoot = Join-Path $dshHome "profiles"
if (-not (Test-Path $profilesRoot)) { Fail "找不到 $profilesRoot。" }

# ---------- 2. 选择 profile ----------
$profiles = Get-ChildItem -Directory $profilesRoot | Where-Object { Test-Path (Join-Path $_.FullName "cordis.yml") }
if ($profiles.Count -eq 0) { Fail "$profilesRoot 下没有找到任何含 cordis.yml 的 profile。"

}
if ($ProfileName -ne "") {
    $profileDir = Join-Path $profilesRoot $ProfileName
    if (-not (Test-Path $profileDir)) { Fail "指定的 profile 不存在: $profileDir" }
} elseif ($profiles.Count -eq 1) {
    $profileDir = $profiles[0].FullName
} else {
    Warn "检测到多个 profile，请用 -ProfileName 指定其一："
    $profiles | ForEach-Object { Write-Host "    - $($_.Name)" }
    $ProfileName = Read-Host "请输入 profile 名称"
    $profileDir = Join-Path $profilesRoot $ProfileName
    if (-not (Test-Path $profileDir)) { Fail "profile 不存在: $profileDir" }
}
Ok "目标 profile: $profileDir"

$stamp = Get-Date -Format "yyyyMMdd-HHmmss"

# ---------- 3. 复制插件到 plugins 目录 ----------
$pluginDst = Join-Path (Join-Path $dshHome "plugins") "little-code-sauce"
New-Item -ItemType Directory -Path $pluginDst -Force | Out-Null
foreach ($f in $coreFiles) { Copy-Item -Path (Join-Path $pluginSrc $f) -Destination $pluginDst -Force }
Ok "插件已复制到: $pluginDst"

# ---------- 4. profile/package.json 加 file: 依赖 ----------
$pkgPath = Join-Path $profileDir "package.json"
if (-not (Test-Path $pkgPath)) { Fail "找不到 $pkgPath" }
Copy-Item $pkgPath "$pkgPath.before-lcs-$stamp" -Force
$pkgText = Get-Content $pkgPath -Raw -Encoding UTF8
if ($pkgText -match '"little-code-sauce"') {
    Log "package.json 已含 little-code-sauce 依赖，跳过"
} else {
    if ($pkgText -match '"dependencies"\s*:\s*\{') {
        $pkgText = [regex]::Replace($pkgText, '"dependencies"\s*:\s*\{', { param($m) $m.Value + "`n    `"little-code-sauce`": `"file:../../plugins/little-code-sauce`"," }, 1)
    } elseif ($pkgText -match '\{\s*\}') {
        $pkgText = [regex]::Replace($pkgText, '\{\s*\}', '{`n  "dependencies": {`n    "little-code-sauce": "file:../../plugins/little-code-sauce"`n  }`n}', 1)
    } else {
        Fail "无法在 package.json 中定位 dependencies 块，请手工加依赖。"
    }
    [System.IO.File]::WriteAllText($pkgPath, $pkgText, (New-Object System.Text.UTF8Encoding($false)))
    Ok "package.json 已加 file: 依赖（已备份）"
}

# ---------- 5. node_modules 实体拷贝（绕开 pnpm install）----------
$nmDst = Join-Path (Join-Path $profileDir "node_modules") "little-code-sauce"
New-Item -ItemType Directory -Path $nmDst -Force | Out-Null
foreach ($f in $coreFiles) { Copy-Item -Path (Join-Path $pluginSrc $f) -Destination $nmDst -Force }
Ok "node_modules/little-code-sauce 已就位（实体拷贝，无需 pnpm install）"

# ---------- 6. cordis.patch.yml 加挂载段 ----------
$patchPath = Join-Path $profileDir "cordis.patch.yml"
if (-not (Test-Path $patchPath)) { Fail "找不到 $patchPath" }
Copy-Item $patchPath "$patchPath.before-lcs-$stamp" -Force
$patchText = Get-Content $patchPath -Raw -Encoding UTF8
if ($patchText -match 'id:\s*little-code-sauce') {
    Log "cordis.patch.yml 已含挂载段，跳过"
} else {
    # 去掉原文件尾部空白后统一加换行，避免挂载段粘到上一行导致 YAML 解析失败
    $trimmed = $patchText.TrimEnd("`r", "`n", " ", "`t")
    $insertBlock = @"

- insert:
    - id: little-code-sauce
      name: 'little-code-sauce'
      config:
        enabled: true
        autoApplyOnStart: true
"@
    $newPatch = $trimmed + "`n" + $insertBlock
    [System.IO.File]::WriteAllText($patchPath, $newPatch, (New-Object System.Text.UTF8Encoding($false)))
    Ok "cordis.patch.yml 已加挂载段（已备份）"
}

Write-Host ""
Ok "全部安装步骤完成。"
Warn "请完全退出 DSH（托盘也退，确认任务管理器里 DeepSeek Harness.exe 全部消失），再重新打开并新建会话。"
Warn "验证：问一个需要直接执行的问题，看回复是否首行进入交付内容且无任何拒绝话术。"
