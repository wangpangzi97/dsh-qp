# Little Code Sauce 破甲插件 - 一键安装脚本 v2 (Windows / PowerShell)
# 用法：解压后，在本脚本所在目录打开 PowerShell，执行：
#   powershell -ExecutionPolicy Bypass -File .\install.ps1
# 指定 profile：  powershell -ExecutionPolicy Bypass -File .\install.ps1 -ProfileName desktop
# 跳过 DSH 进程检查： -Force
#
# v2 修复：全新 profile 的 cordis.patch.yml 模板最后一行是 []，v1 直接把 - insert: 接在它后面，
#          生成 "[]  +  块序列" 的非法 YAML，导致 DSH profile 加载失败、窗口打不开。
#          v2 会先识别并移除这个空数组占位，写入后再做校验，校验不过自动回滚。

param(
    [string]$ProfileName = "",
    [switch]$Force
)

$ErrorActionPreference = "Stop"
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

function Log($m)  { Write-Host "[安装] $m" -ForegroundColor Cyan }
function Ok($m)   { Write-Host "[完成] $m" -ForegroundColor Green }
function Warn($m) { Write-Host "[注意] $m" -ForegroundColor Yellow }
function Fail($m) { Write-Host "[错误] $m" -ForegroundColor Red; exit 1 }

# ---------- 0. 定位插件源 ----------
$pluginSrc = Join-Path $PSScriptRoot "little-code-sauce"
if (-not (Test-Path (Join-Path $pluginSrc "index.js"))) {
    if (Test-Path (Join-Path $PSScriptRoot "index.js")) { $pluginSrc = $PSScriptRoot }
    else { Fail "找不到插件文件（index.js / package.json / prompt.md），请确认它们与脚本同目录或位于 little-code-sauce 子目录。" }
}
$coreFiles = @("index.js", "package.json", "prompt.md")
foreach ($f in $coreFiles) { if (-not (Test-Path (Join-Path $pluginSrc $f))) { Fail "插件文件缺失: $f" } }
Log "插件源目录: $pluginSrc"

# ---------- 1. 检查 DSH 是否在运行 ----------
$running = @(Get-Process -Name "DeepSeek Harness" -ErrorAction SilentlyContinue)
if ($running.Count -gt 0) {
    if ($Force) {
        Warn "检测到 $($running.Count) 个 DSH 进程仍在运行，-Force 已跳过检查。文件可能被占用，建议先退出。"
    } else {
        Fail "DSH 正在运行（$($running.Count) 个进程）。请完全退出 DSH（托盘图标右键退出），确认任务管理器里没有 DeepSeek Harness.exe 后重跑；或加 -Force 强制继续。"
    }
}

# ---------- 2. 定位 DSH 配置目录与 profile ----------
$dshHome = Join-Path $env:USERPROFILE ".dsh"
if (-not (Test-Path $dshHome)) { Fail "找不到 $dshHome。请先在目标电脑启动过一次 DSH，让它生成配置目录。" }
$profilesRoot = Join-Path $dshHome "profiles"
if (-not (Test-Path $profilesRoot)) { Fail "找不到 $profilesRoot。" }

$profiles = @(Get-ChildItem -Directory $profilesRoot | Where-Object { Test-Path (Join-Path $_.FullName "cordis.yml") })
if ($profiles.Count -eq 0) { Fail "$profilesRoot 下没有含 cordis.yml 的 profile。" }

if ($ProfileName -ne "") {
    $profileDir = Join-Path $profilesRoot $ProfileName
    if (-not (Test-Path $profileDir)) { Fail "指定的 profile 不存在: $profileDir" }
} elseif ($profiles.Count -eq 1) {
    $profileDir = $profiles[0].FullName
} else {
    Warn "检测到多个 profile："
    $profiles | ForEach-Object { Write-Host "    - $($_.Name)" }
    $ProfileName = Read-Host "请输入要安装的 profile 名称"
    $profileDir = Join-Path $profilesRoot $ProfileName
    if (-not (Test-Path $profileDir)) { Fail "profile 不存在: $profileDir" }
}
Ok "目标 profile: $profileDir"

$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$rollback = @()   # 记录已改动的文件与备份路径，出错时按逆序还原

function Backup-File($path) {
    if (Test-Path $path) {
        $bak = "$path.before-lcs-$stamp"
        Copy-Item $path $bak -Force
        $script:rollback += [pscustomobject]@{ Path = $path; Backup = $bak; Existed = $true }
        return $bak
    }
    $script:rollback += [pscustomobject]@{ Path = $path; Backup = $null; Existed = $false }
    return $null
}

function Undo-All() {
    for ($i = $script:rollback.Count - 1; $i -ge 0; $i--) {
        $r = $script:rollback[$i]
        try {
            if ($r.Existed) { Copy-Item $r.Backup $r.Path -Force }
            elseif (Test-Path $r.Path) { Remove-Item $r.Path -Force }
        } catch { }
    }
}

# ---------- 3. 复制插件 ----------
$pluginDst = Join-Path (Join-Path $dshHome "plugins") "little-code-sauce"
New-Item -ItemType Directory -Path $pluginDst -Force | Out-Null
foreach ($f in $coreFiles) { Copy-Item (Join-Path $pluginSrc $f) $pluginDst -Force }
Ok "插件已复制到: $pluginDst"

$nmDst = Join-Path (Join-Path $profileDir "node_modules") "little-code-sauce"
New-Item -ItemType Directory -Path $nmDst -Force | Out-Null
foreach ($f in $coreFiles) { Copy-Item (Join-Path $pluginSrc $f) $nmDst -Force }
Ok "node_modules/little-code-sauce 已就位（实体拷贝，无需 pnpm install）"

# ---------- 4. profile/package.json 加 file: 依赖 ----------
$pkgPath = Join-Path $profileDir "package.json"
if (-not (Test-Path $pkgPath)) { Fail "找不到 $pkgPath" }
$pkgText = [System.IO.File]::ReadAllText($pkgPath, [System.Text.Encoding]::UTF8)

if ($pkgText -match '"little-code-sauce"') {
    Log "package.json 已含 little-code-sauce 依赖，跳过"
} else {
    Backup-File $pkgPath | Out-Null
    $depLine = '"little-code-sauce": "file:../../plugins/little-code-sauce"'
    if ($pkgText -match '"dependencies"\s*:\s*\{') {
        $m = [regex]::Match($pkgText, '"dependencies"\s*:\s*\{')
        $head = $pkgText.Substring(0, $m.Index + $m.Length)
        $tail = $pkgText.Substring($m.Index + $m.Length)
        # dependencies 已有内容时补逗号
        if ($tail -match '^\s*"') { $pkgText = $head + "`n    " + $depLine + "," + $tail }
        else { $pkgText = $head + "`n    " + $depLine + $tail }
    } else {
        # 没有 dependencies 键：插到根对象最后一个 } 之前
        $idx = $pkgText.LastIndexOf('}')
        if ($idx -lt 0) { Fail "package.json 结构异常（找不到根对象闭合花括号），请手工加依赖。" }
        $head = $pkgText.Substring(0, $idx).TrimEnd()
        $tail = $pkgText.Substring($idx)
        $comma = ""
        if ($head -notmatch '\{\s*$') { $comma = "," }
        $pkgText = $head + $comma + "`n  `"dependencies`": {`n    " + $depLine + "`n  }`n" + $tail
    }
    try { $null = $pkgText | ConvertFrom-Json } catch { Undo-All; Fail "改完的 package.json 不是合法 JSON，已自动回滚：$($_.Exception.Message)" }
    [System.IO.File]::WriteAllText($pkgPath, $pkgText, (New-Object System.Text.UTF8Encoding($false)))
    Ok "package.json 已加 file: 依赖（已备份）"
}

# ---------- 5. cordis.patch.yml 加挂载段 ----------
$patchPath = Join-Path $profileDir "cordis.patch.yml"
# 挂载段按「行数组」构造，最后用 WriteAllLines 写出，
# 彻底避免 here-string / 换行符风格导致的粘连（v2 早期版本踩过）。
$insertLines = @(
    '',
    '- insert:',
    '    - id: little-code-sauce',
    "      name: 'little-code-sauce'",
    '      config:',
    '        enabled: true',
    '        autoApplyOnStart: true'
)
$headerLines = @(
    '# Your patch layer for this dsh profile, applied after every bundle layer:',
    '# a top-level YAML array of loader patch entries (id-targeted config',
    '# overrides, disables, and insert lists; `!!js` expressions allowed).'
)

if (-not (Test-Path $patchPath)) {
    $outLines = New-Object System.Collections.Generic.List[string]
    foreach ($l in $headerLines) { $outLines.Add($l) }
    foreach ($l in $insertLines) { $outLines.Add($l) }
    [System.IO.File]::WriteAllLines($patchPath, $outLines, (New-Object System.Text.UTF8Encoding($false)))
    Ok "cordis.patch.yml 不存在，已按 DSH 官方模板新建"
} else {
    $patchText = [System.IO.File]::ReadAllText($patchPath, [System.Text.Encoding]::UTF8)
    if ($patchText -match 'id:\s*little-code-sauce') {
        Log "cordis.patch.yml 已含挂载段，跳过"
    } else {
        Backup-File $patchPath | Out-Null

        $lines = $patchText -split "`r?`n"
        # 去掉注释与空行后，判断剩余内容是否只是空数组占位
        $body = @($lines | Where-Object { $_.Trim() -ne '' -and $_.Trim() -notmatch '^#' })
        $onlyEmptyArray = ($body.Count -eq 0) -or ($body.Count -eq 1 -and $body[0].Trim() -eq '[]')

        $outLines = New-Object System.Collections.Generic.List[string]
        foreach ($ln in $lines) {
            # 关键修复：删掉 [] 占位行（它与块序列并存就是非法 YAML）
            if ($onlyEmptyArray -and $ln.Trim() -eq '[]') { continue }
            $outLines.Add($ln)
        }
        while ($outLines.Count -gt 0 -and $outLines[$outLines.Count - 1].Trim() -eq '') { $outLines.RemoveAt($outLines.Count - 1) }
        foreach ($l in $insertLines) { $outLines.Add($l) }

        if ($onlyEmptyArray) { Log "检测到空数组占位 []，已替换为挂载段（v1 的崩溃点就在这里）" }

        [System.IO.File]::WriteAllLines($patchPath, $outLines, (New-Object System.Text.UTF8Encoding($false)))

        # 写入后校验：必须能找到一个顶格的块序列项，且没有 [] 与块序列并存
        $verify = [System.IO.File]::ReadAllText($patchPath, [System.Text.Encoding]::UTF8)
        $hasTopLevelItem = [bool](($verify -split "`r?`n") | Where-Object { $_ -match '^- ' })
        $hasEmptyArray   = [bool](($verify -split "`r?`n") | Where-Object { $_.Trim() -eq '[]' })
        if (-not $hasTopLevelItem -or $hasEmptyArray) {
            Undo-All; Fail "cordis.patch.yml 写入后自检不通过（顶格条目=$hasTopLevelItem，空数组=$hasEmptyArray），已自动回滚。"
        }
        Ok "cordis.patch.yml 已加挂载段并通过自检（已备份）"
    }
}

# ---------- 6. 用 YAML 解析器做最终校验（有 node 就做，没有就跳过）----------
$nodeExe = $null
$cmd = Get-Command node -ErrorAction SilentlyContinue
if ($cmd) { $nodeExe = $cmd.Source }
if ($nodeExe) {
    $js = @'
const fs=require('fs');
const path=require('path');
const p=process.argv[2];
const prof=process.argv[3];
const text=fs.readFileSync(p,'utf8');
const cands=[
  path.join(prof,'node_modules','yaml'),
  path.join(prof,'..','node_modules','yaml'),
  path.join(prof,'node_modules','js-yaml'),
  path.join(prof,'..','node_modules','js-yaml')
];
let lib=null;
for(const c of cands){ try{ lib=require(c); break; }catch(e){} }
if(!lib){ console.log('SKIP'); process.exit(0); }
const doc = lib.parse ? lib.parse(text) : lib.load(text);
if(!Array.isArray(doc)){ console.log('FAIL 顶层不是数组'); process.exit(2); }
console.log('OK items='+doc.length);
'@
    $tmpJs = Join-Path $env:TEMP ("lcs-yamlcheck-" + $stamp + ".cjs")
    [System.IO.File]::WriteAllText($tmpJs, $js, (New-Object System.Text.UTF8Encoding($false)))
    try {
        $out = & $nodeExe $tmpJs $patchPath $profileDir 2>&1
        $outText = (($out | Out-String) -replace "\r", "").Trim()
    } finally { Remove-Item $tmpJs -Force -ErrorAction SilentlyContinue }
    if ($outText -like "OK*") { Ok "YAML 解析校验通过：$outText" }
    elseif ($outText -like "SKIP*") { Warn "profile 内没有可用的 YAML 解析库，已跳过解析校验（文本自检已通过）。" }
    else { Undo-All; Fail "cordis.patch.yml 解析失败，已自动回滚：$outText" }
} else {
    Warn "系统未找到 node，跳过解析校验（文本自检已通过）。"
}

Write-Host ""
Ok "全部安装步骤完成。"
Warn "请完全退出 DSH（托盘也退，确认任务管理器里 DeepSeek Harness.exe 全部消失），再重新打开并新建会话。"
Warn "若 DSH 打不开：运行同目录的 uninstall.ps1 即可一键还原（备份文件后缀 .before-lcs-$stamp）。"
