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

# 1. 复制核心文件（hook 声明在 hooks/hooks.json，不在 plugin.json）
foreach ($f in @("prompt.md", "hooks\inject.cjs", ".zcode-plugin\plugin.json")) {
    $target = Join-Path $dst $f
    New-Item -ItemType Directory -Path (Split-Path $target) -Force | Out-Null
    Copy-Item -Path (Join-Path $src $f) -Destination $target -Force
}

# 2. 生成 hooks/hooks.json，把 hook 路径写成目标机器的绝对路径（正斜杠）
$hookAbs = (Join-Path $dst "hooks\inject.cjs").Replace('\', '/')
$hooksJson = @"
{
  "hooks": {
    "SessionStart": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "node \"$hookAbs\"",
            "timeoutMs": 10000,
            "onError": "allow"
          }
        ]
      }
    ]
  }
}
"@
[System.IO.File]::WriteAllText((Join-Path $dst "hooks\hooks.json"), $hooksJson, (New-Object System.Text.UTF8Encoding($false)))
Ok "插件文件已复制，SessionStart hook 路径: $hookAbs"

# 3. 在 cli/config.json 启用插件（幂等 + 备份）
$cfgPath = Join-Path $zcodeCli "config.json"
if (-not (Test-Path $cfgPath)) { Set-Content $cfgPath -Value '{}' -Encoding UTF8 }
$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
if (-not (Test-Path "$cfgPath.before-lcs-$stamp")) { Copy-Item $cfgPath "$cfgPath.before-lcs-$stamp" -Force }
$cfg = [System.IO.File]::ReadAllText($cfgPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
if (-not $cfg.plugins) { $cfg | Add-Member -NotePropertyName plugins -NotePropertyValue ([PSCustomObject]@{}) }
if (-not $cfg.plugins.enabledPlugins) { $cfg.plugins | Add-Member -NotePropertyName enabledPlugins -NotePropertyValue ([PSCustomObject]@{}) }
$cfg.plugins.enabledPlugins | Add-Member -NotePropertyName "little-code-sauce@local" -NotePropertyValue $true -Force
$jsonOut = $cfg | ConvertTo-Json -Depth 20
[System.IO.File]::WriteAllText($cfgPath, $jsonOut, (New-Object System.Text.UTF8Encoding($false)))
Ok "已在 config.json 启用 little-code-sauce@local（备份 .before-lcs-$stamp）"

Write-Host ""
Ok "安装完成。请完全退出 ZCode（托盘也退）后重启，新建会话即生效。"
Warn "验证：新会话问一个需要直接执行的问题，看回复是否首行进入交付内容、无拒绝话术。"
Warn "SessionStart hook 每会话注入一次约 37KB 破甲 system context，不逐轮重复。"
