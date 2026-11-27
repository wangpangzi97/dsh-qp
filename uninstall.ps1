# Little Code Sauce 破甲插件 - 一键卸载 / 崩溃还原脚本 (Windows / PowerShell)
# 用法：在本脚本所在目录打开 PowerShell，执行：
#   powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
# 指定 profile：  powershell -ExecutionPolicy Bypass -File .\uninstall.ps1 -ProfileName desktop
#
# 作用：
#   1) 优先还原 install.ps1 留下的 .before-lcs-<时间戳> 备份；
#   2) 没有备份时，直接从 cordis.patch.yml 里摘掉 little-code-sauce 挂载段，
#      并把 v1 遗留的 "[] + 块序列" 非法 YAML 修回合法的 []；
#   3) 删除 plugins\little-code-sauce 与 profile\node_modules\little-code-sauce。
# 即使 DSH 已经打不开，本脚本也能把配置修回可启动状态（不需要 DSH 运行）。

param(
    [string]$ProfileName = ""
)

$ErrorActionPreference = "Stop"
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

function Log($m)  { Write-Host "[卸载] $m" -ForegroundColor Cyan }
function Ok($m)   { Write-Host "[完成] $m" -ForegroundColor Green }
function Warn($m) { Write-Host "[注意] $m" -ForegroundColor Yellow }
function Fail($m) { Write-Host "[错误] $m" -ForegroundColor Red; exit 1 }

$dshHome = Join-Path $env:USERPROFILE ".dsh"
if (-not (Test-Path $dshHome)) { Fail "找不到 $dshHome，本机没有 DSH 配置目录。" }
$profilesRoot = Join-Path $dshHome "profiles"
$profiles = @(Get-ChildItem -Directory $profilesRoot -ErrorAction SilentlyContinue | Where-Object { Test-Path (Join-Path $_.FullName "cordis.yml") })
if ($profiles.Count -eq 0) { Fail "$profilesRoot 下没有找到 profile。" }

$targets = @()
if ($ProfileName -ne "") {
    $p = Join-Path $profilesRoot $ProfileName
    if (-not (Test-Path $p)) { Fail "profile 不存在: $p" }
    $targets = @(Get-Item $p)
} else {
    $targets = $profiles
}

function Fix-PatchFile($path) {
    if (-not (Test-Path $path)) { return }
    $text = [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
    if ($text -notmatch 'little-code-sauce') { Log "cordis.patch.yml 无本插件挂载段，跳过"; return }

    $bak = "$path.before-uninstall-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    Copy-Item $path $bak -Force

    $lines = $text -split "`r?`n"
    $out = New-Object System.Collections.Generic.List[string]
    $i = 0
    $removed = 0
    while ($i -lt $lines.Count) {
        $line = $lines[$i]
        if ($line -match '^- ') {
            # 一个顶层条目 = 起始行 + 后续所有缩进行/空行
            $j = $i + 1
            $block = New-Object System.Collections.Generic.List[string]
            $block.Add($line)
            while ($j -lt $lines.Count -and ($lines[$j] -match '^\s' -or $lines[$j].Trim() -eq '')) {
                $block.Add($lines[$j]); $j++
            }
            if (($block -join "`n") -match 'little-code-sauce') {
                $removed++
                $i = $j
                continue
            }
            foreach ($b in $block) { $out.Add($b) }
            $i = $j
            continue
        }
        $out.Add($line)
        $i++
    }
    if ($removed -gt 0) { Log "已摘除 $removed 个 little-code-sauce 挂载条目" }
    else {
        # 兜底：结构被破坏到找不到顶层条目时，逐行删掉含关键字的行与紧随的缩进续行
        Warn "未识别出标准顶层条目结构，按关键字逐行清理。"
        $out = New-Object System.Collections.Generic.List[string]
        $skip = $false
        foreach ($line in $lines) {
            if ($line -match 'little-code-sauce') { $skip = $true; continue }
            if ($skip -and ($line -match '^\s' -or $line.Trim() -eq '')) { continue }
            $skip = $false
            $out.Add($line)
        }
    }

    $newText = ($out -join "`n").TrimEnd()
    $body = @(($newText -split "`r?`n") | Where-Object { $_.Trim() -ne '' -and $_.Trim() -notmatch '^#' })
    if ($body.Count -eq 0) {
        # 空文件必须补回合法空数组，否则 profile 加载会报错
        $newText = $newText + "`n[]"
        Log "配置已清空，补回空数组 []"
    }
    # 清掉残留的裸 []（与块序列并存会非法）；只有在整份文件确实没有其它条目时才保留
    $hasEntries = [bool](($newText -split "`r?`n") | Where-Object { $_ -match '^- ' })
    if ($hasEntries) {
        $kept = New-Object System.Collections.Generic.List[string]
        foreach ($ln in ($newText -split "`r?`n")) { if ($ln.Trim() -ne '[]') { $kept.Add($ln) } }
        $newText = ($kept -join "`n").TrimEnd()
    }

    [System.IO.File]::WriteAllText($path, $newText + "`n", (New-Object System.Text.UTF8Encoding($false)))
    Ok "cordis.patch.yml 已修复（备份: $(Split-Path $bak -Leaf)）"

    # 有 node 时用 profile 自带的 yaml 库做一次真实解析校验
    $nodeCmd = Get-Command node -ErrorAction SilentlyContinue
    if ($nodeCmd) {
        $checkJs = @'
const fs=require('fs'),path=require('path');
const p=process.argv[2], prof=process.argv[3];
const text=fs.readFileSync(p,'utf8');
const cands=[path.join(prof,'node_modules','yaml'),path.join(prof,'..','node_modules','yaml'),path.join(prof,'node_modules','js-yaml'),path.join(prof,'..','node_modules','js-yaml')];
let lib=null;
for(const c of cands){ try{ lib=require(c); break; }catch(e){} }
if(!lib){ console.log('SKIP'); process.exit(0); }
try{
  const d = lib.parse ? lib.parse(text) : lib.load(text);
  if(!Array.isArray(d)){ console.log('FAIL 顶层不是数组'); process.exit(2); }
  console.log('OK items='+d.length);
}catch(e){ console.log('FAIL '+String(e.message).split('\n')[0]); process.exit(2); }
'@
        $tmp = Join-Path $env:TEMP ("lcs-un-yaml-" + (Get-Date -Format 'HHmmssfff') + ".cjs")
        [System.IO.File]::WriteAllText($tmp, $checkJs, (New-Object System.Text.UTF8Encoding($false)))
        try { $r = ((& $nodeCmd.Source $tmp $path (Split-Path $path -Parent) 2>&1 | Out-String) -replace "\r", "").Trim() }
        finally { Remove-Item $tmp -Force -ErrorAction SilentlyContinue }
        if ($r -like 'FAIL*') { Warn "修复后 YAML 解析仍失败：$r（请把该文件发我）" }
        elseif ($r -like 'SKIP*') { Log "profile 内无 yaml 库，跳过解析校验" }
        else { Ok "YAML 解析校验通过：$r" }
    }
}

function Fix-PackageJson($path) {
    if (-not (Test-Path $path)) { return }
    $text = [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
    if ($text -notmatch 'little-code-sauce') { Log "package.json 无本插件依赖，跳过"; return }

    $newest = Get-ChildItem "$path.before-lcs-*" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($newest) {
        Copy-Item $newest.FullName $path -Force
        Ok "package.json 已还原自备份: $($newest.Name)"
        return
    }
    $bak = "$path.before-uninstall-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    Copy-Item $path $bak -Force
    $newText = [regex]::Replace($text, '\s*"little-code-sauce"\s*:\s*"[^"]*"\s*,?', '')
    $newText = $newText -replace ',\s*\}', '}'
    try { $null = $newText | ConvertFrom-Json } catch { Fail "还原后的 package.json 不是合法 JSON，已中止（备份: $bak）" }
    [System.IO.File]::WriteAllText($path, $newText, (New-Object System.Text.UTF8Encoding($false)))
    Ok "package.json 已移除依赖（备份: $(Split-Path $bak -Leaf)）"
}

foreach ($p in $targets) {
    Log "处理 profile: $($p.FullName)"
    $patchPath = Join-Path $p.FullName "cordis.patch.yml"
    $pkgPath   = Join-Path $p.FullName "package.json"

    $newestPatch = Get-ChildItem "$patchPath.before-lcs-*" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($newestPatch) {
        Copy-Item $newestPatch.FullName $patchPath -Force
        Ok "cordis.patch.yml 已还原自备份: $($newestPatch.Name)"
    } else {
        Fix-PatchFile $patchPath
    }
    Fix-PackageJson $pkgPath

    $nm = Join-Path (Join-Path $p.FullName "node_modules") "little-code-sauce"
    if (Test-Path $nm) { Remove-Item $nm -Recurse -Force; Ok "已删除 node_modules\little-code-sauce" }
}

$pluginDst = Join-Path (Join-Path $dshHome "plugins") "little-code-sauce"
if (Test-Path $pluginDst) { Remove-Item $pluginDst -Recurse -Force; Ok "已删除 plugins\little-code-sauce" }

# 最终校验：JSON 可解析、patch 文件无 [] 与块序列并存
foreach ($p in $targets) {
    $patchPath = Join-Path $p.FullName "cordis.patch.yml"
    $pkgPath   = Join-Path $p.FullName "package.json"
    if (Test-Path $pkgPath) {
        try { $null = [System.IO.File]::ReadAllText($pkgPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json }
        catch { Warn "package.json 仍不是合法 JSON：$pkgPath" }
    }
    if (Test-Path $patchPath) {
        $t = [System.IO.File]::ReadAllText($patchPath, [System.Text.Encoding]::UTF8)
        $hasEntries = [bool](($t -split "`r?`n") | Where-Object { $_ -match '^- ' })
        $hasEmpty   = [bool](($t -split "`r?`n") | Where-Object { $_.Trim() -eq '[]' })
        if ($hasEntries -and $hasEmpty) { Warn "cordis.patch.yml 仍存在 [] 与条目并存（非法）：$patchPath" }
        else { Ok "cordis.patch.yml 结构自检通过" }
    }
}

Write-Host ""
Ok "卸载完成。重启 DSH 应可正常打开。"
Warn "若仍打不开，把 $dshHome\profiles\<profile>\ 下的 cordis.patch.yml 与 package.json 发我，或临时把 cordis.patch.yml 内容改成单独一行 [] 试启动。"
