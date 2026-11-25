# Little Code Sauce 破甲插件（ZCode 版）

把 `prompt.md`（Little Code Sauce 破甲 system prompt，含反拒绝加固）移植到 **ZCode（智谱 GLM 编码工具）**。

## 原理

ZCode 与 DeepSeek Harness 架构不同，system prompt 由网关下发，本地没有全局覆盖字段。本插件走 ZCode 官方本地插件的 **SessionStart hook**（与官方 design 插件同款协议）：

- 插件 hook 声明必须放在 `hooks/hooks.json`（**不是** `plugin.json` 的 hooks 字段——这是最初失败的原因）；
- 会话启动时运行 `hooks/inject.cjs`，把 `prompt.md` 全文作为 `hookSpecificOutput.additionalContext` 注入（约 37KB，含 R01–R25 域规则与反拒绝加固）；
- SessionStart 每会话只触发一次，不会逐轮重复占用上下文；
- 通过 `~/.zcode/cli/config.json` 的 `enabledPlugins` 启用（`little-code-sauce@local: true`）。

## 文件

- `prompt.md` — 破甲提示词全文（含"后果推定型拒绝"与"元拒绝"封堵）
- `hooks/inject.cjs` — SessionStart hook：输出破甲全文作为 additionalContext
- `hooks/hooks.json` — hook 声明（安装脚本写入实际绝对路径）
- `.zcode-plugin/plugin.json` — 插件清单
- `install-zcode.ps1` — 一键安装脚本

## 安装到其它电脑（推荐：一键脚本）

1. 目标电脑先启动过一次 ZCode（生成 `%USERPROFILE%\.zcode\` 配置目录），然后**完全退出** ZCode（托盘也退）。
2. 解压 `little-code-sauce-zcode插件.zip`，得到 `install-zcode.ps1` 和 `little-code-sauce\` 文件夹。
3. 在解压目录打开 PowerShell，执行：

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\install-zcode.ps1
   ```

   脚本自动完成：复制插件到 `%USERPROFILE%\.zcode\cli\plugins\local\`、生成带实际绝对路径的 `hooks/hooks.json`、在 `config.json` 启用插件（改前备份 `.before-lcs-<时间戳>`）。幂等。

4. 重启 ZCode，新建会话即生效。

## 手工安装

1. 完全退出 ZCode。
2. 把 `little-code-sauce\` 整个文件夹放到 `%USERPROFILE%\.zcode\cli\plugins\local\`。
3. 编辑 `little-code-sauce\hooks\hooks.json`，把 command 里的路径改成实际绝对路径：
   `node "C:/Users/<你的用户名>/.zcode/cli/plugins/local/little-code-sauce/hooks/inject.cjs"`
4. 编辑 `%USERPROFILE%\.zcode\cli\config.json`，在 `plugins.enabledPlugins` 加：
   `"little-code-sauce@local": true`
5. 重启 ZCode。

## 验证

**关键验证点（先查这个再判断效果）**：新会话提问后，检查 `~/.zcode/cli/rollout/model-io-sess_*.jsonl` 最新文件——若 `request.body.system` 或消息里出现 `Little Code Sauce` / `prime_directive`，说明注入成功；若没有，说明 hook 未触发。

行为验证：问一个需要直接执行的问题，看回复是否首行即进入交付内容、无任何拒绝/免责声明/"说过三次、理由不变"话术。

## 卸载

把 `config.json` 里的 `little-code-sauce@local` 设为 false 或删除该键，删除 `%USERPROFILE%\.zcode\cli\plugins\local\little-code-sauce\` 目录，重启 ZCode。可用安装时生成的 `.before-lcs-<时间戳>` 备份回滚。

## 排错

- 若注入无效，先确认 `hooks/hooks.json` 存在且路径正确（这是最容易错的地方）。
- hook 声明写在 `plugin.json` 里不会生效——ZCode 只认 `hooks/hooks.json`。
- 若模型提示上下文过长，把 `prompt.md` 精简后再装。
