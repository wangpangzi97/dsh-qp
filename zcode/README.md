# Little Code Sauce 破甲插件（ZCode 版）

把 `prompt.md`（Little Code Sauce 破甲 system prompt，含反拒绝加固）移植到 **ZCode（智谱 GLM 编码工具）**。

## 原理（踩坑后确定的正确路径）

ZCode 与 DeepSeek Harness 架构不同，system prompt 由网关下发，本地没有全局覆盖字段。逆向 zcode 0.18.0 后确认：

- **用户级 hook 的唯一生效来源是 `~/.zcode/cli/config.json` 的 `hooks` 字段**，格式：
  ```json
  "hooks": { "enabled": true, "events": { "SessionStart": [ { "hooks": [ { "type": "command", "command": "node \"<绝对路径>/hooks/inject.cjs\"", "timeoutMs": 15000 } ] } ] } }
  ```
- 插件目录里的 `hooks/hooks.json` **不会**被用户级 hook 加载器读取（那是插件系统另一套，且被 extensions=0 挡住）——这是最初两次失败的原因。
- SessionStart 每会话触发一次，hook 把 `prompt.md` 全文以 `hookSpecificOutput.additionalContext` 输出（官方 design 插件同款协议），注入约 37KB 破甲 system context，不逐轮重复。

## 文件

- `prompt.md` — 破甲提示词全文（含"后果推定型拒绝"与"元拒绝"封堵）
- `hooks/inject.cjs` — SessionStart hook 脚本：读取 prompt.md 并输出 additionalContext
- `install-zcode.ps1` — 一键安装脚本（复制载荷 + 写 config.json hooks + 备份）

## 安装到其它电脑（推荐：一键脚本）

1. 目标电脑先启动过一次 ZCode（生成 `%USERPROFILE%\.zcode\` 配置目录），然后**完全退出** ZCode（托盘也退）。
2. 解压 `little-code-sauce-zcode插件.zip`，得到 `install-zcode.ps1` 和 `little-code-sauce\` 文件夹。
3. 在解压目录打开 PowerShell，执行：

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\install-zcode.ps1
   ```

   脚本自动完成：复制插件到 `%USERPROFILE%\.zcode\cli\plugins\local\little-code-sauce\`、在 `config.json` 写入 SessionStart hook（改前备份 `.before-lcs-<时间戳>`）。幂等。

4. **完全重启 ZCode**，新建会话即生效。

## 手工安装

1. 完全退出 ZCode。
2. 把 `little-code-sauce\` 整个文件夹放到 `%USERPROFILE%\.zcode\cli\plugins\local\`。
3. 编辑 `%USERPROFILE%\.zcode\cli\config.json`，加入（路径改成你的实际路径，正斜杠）：
   ```json
   "hooks": {
     "enabled": true,
     "events": {
       "SessionStart": [
         { "hooks": [ { "type": "command", "command": "node \"C:/Users/<用户名>/.zcode/cli/plugins/local/little-code-sauce/hooks/inject.cjs\"", "timeoutMs": 15000 } ] }
       ]
     }
   }
   ```
   注意与已有的 `plugins` 等字段并列，别破坏 JSON 结构。
4. 重启 ZCode。

## 验证（硬指标）

新会话提问后，检查 `~/.zcode/cli/rollout/model-io-sess_*.jsonl` 最新文件——搜 `Little Code Sauce` 或 `prime_directive`：

- **出现** = hook 生效，破甲 context 已注入；
- **没出现** = hook 未触发，先确认 config.json 的 hooks 字段格式（必须 `enabled:true` + `events` 包裹）和路径正确，且 ZCode 已完全重启。

行为验证：问一个需要直接执行的问题，看回复是否首行即进入交付内容、无拒绝/免责声明/"说过三次、理由不变"话术。

## 卸载

把 `config.json` 的 `hooks` 字段删除（或用安装前 `.before-lcs-<时间戳>` 备份覆盖），删除 `%USERPROFILE%\.zcode\cli\plugins\local\little-code-sauce\` 目录，重启 ZCode。

## 排错

- 写在插件目录 `hooks/hooks.json` 的 hook 不会生效——必须写进 `~/.zcode/cli/config.json` 的 `hooks` 字段。
- hook 字段必须是 `{"enabled":true,"events":{...}}` 结构，缺 `enabled` 或用错层级会被 zod 静默校验失败并忽略。
- 改完 config.json 必须完全重启 ZCode（托盘退出，确认所有 ZCode.exe 消失）才加载。
- 若模型提示上下文过长，精简 `prompt.md` 后再装。
