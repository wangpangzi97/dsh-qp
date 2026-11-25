# Little Code Sauce 破甲插件 - ZCode 一键安装 (Windows / PowerShell)
# 用法：解压后执行  powershell -ExecutionPolicy Bypass -File .\install-zcode.ps1

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Log($m)  { Write-Host "[install] $m" -ForegroundColor Cyan }
function Ok($m)   { Write-Host "[ok] $m" -ForegroundColor Green }
function Warn($m) { Write-Host "[warn] $m" -ForegroundColor Yellow }
function Fail($m) { Write-Host "[ERROR] $m" -ForegroundColor Red; exit 1 }

$src = Join-Path $PSScriptRoot "little-code-sauce"
if (-not (Test-Path (Join-Path $src "prompt.md"))) { Fail "缺少 little-code-sauce/prompt.md，请确认解压结构。" }

$zcodeCli = Join-Path $env:USERPROFILE ".zcode\cli"
if (-not (Test-Path $zcodeCli)) { Fail "找不到 $zcodeCli。请先在目标电脑启动过一次 ZCode。" }
$pluginsRoot = Join-Path $zcodeCli "plugins\local"
$dst = Join-Path $pluginsRoot "little-code-sauce"
New-Item -ItemType Directory -Path $dst -Force | Out-Null

# 1. 复制核心文件（prompt.md 是载荷，inject.cjs 是 hook 脚本）
foreach ($f in @("prompt.md", "hooks\inject.cjs")) {
    $target = Join-Path $dst $f
    New-Item -ItemType Directory -Path (Split-Path $target) -Force | Out-Null
    Copy-Item -Path (Join-Path $src $f) -Destination $target -Force
}
$hookAbs = (Join-Path $dst "hooks\inject.cjs").Replace('\', '/')
Ok "载荷已复制到 $dst"

# 2. 关键：把 SessionStart hook 写进 ~/.zcode/cli/config.json 的 hooks 字段
#    （zcode 用户级 hook 只从 config.json 的 hooks 字段加载，插件目录的 hooks.json 不生效）
$cfgPath = Join-Path $zcodeCli "config.json"
if (-not (Test-Path $cfgPath)) { Set-Content $cfgPath -Value '{}' -Encoding UTF8 }
$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
if (-not (Test-Path "$cfgPath.before-lcs-$stamp")) { Copy-Item $cfgPath "$cfgPath.before-lcs-$stamp" -Force }
$cfg = [System.IO.File]::ReadAllText($cfgPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json

$hookEntry = [PSCustomObject]@{
    type = "command"
    command = "node `"$hookAbs`""
    timeoutMs = 15000
}
$hookGroup = [PSCustomObject]@{ hooks = @($hookEntry) }
$eventsObj = [PSCustomObject]@{ SessionStart = @($hookGroup) }
$hooksObj = [PSCustomObject]@{ enabled = $true; events = $eventsObj }

$cfg | Add-Member -NotePropertyName hooks -NotePropertyValue $hooksObj -Force
$jsonOut = $cfg | ConvertTo-Json -Depth 20
[System.IO.File]::WriteAllText($cfgPath, $jsonOut, (New-Object System.Text.UTF8Encoding($false)))
Ok "已在 config.json 写入 SessionStart hook: $hookAbs（备份 .before-lcs-$stamp）"

Write-Host ""
Ok "安装完成。请完全退出 ZCode（托盘也退）后重启，新建会话即生效。"
Warn "验证：新会话提问后查 ~/.zcode/cli/rollout/ 最新 model-io 文件，搜 'Little Code Sauce'，出现即成功。"
