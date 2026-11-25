# Little Code Sauce 破甲插件（ZCode 版）

把 `prompt.md`（Little Code Sauce 破甲 system prompt，含反拒绝加固）移植到 **ZCode（智谱 GLM 编码工具）**。

## 原理（踩坑后确定的正确路径）

ZCode 与 DeepSeek Harness 架构不同，system prompt 由网关下发，本地没有全局覆盖字段。逆向 zcode 0.18.0 后确认：

- **用户级 hook 的唯一生效来源是 `~/.zcode/cli/config.json` 的 `hooks` 字段**，格式：
  ```json
  "hooks": { "enabled": true, "events": { "SessionStart": [ { "hooks": [ { "type": "command", "command": "node \"<绝对路径>/hooks/inject.cjs\"", "timeoutMs": 15000 } ] } ] } }
  ```
- 插件目录里的 `hooks/hooks.json` **不会**被用户级 hook 加载器读取（那是插件系统另一套，且被 extensions=0 挡住）——这是最初两次失败的原因。
- SessionStart 每会话触发一次，hook 把 `prompt.md` 以 `hookSpecificOutput.additionalContext` 输出（官方 design 插件同款协议），不逐轮重复。
- **关键限制（踩坑）**：zcode 默认 `maxOutputBytes=32768`，hook stdout 超限会被整段丢弃；CLI 内 `Gmc=24000` 还会把 SessionStart hook context 截到 24000 字符。所以本包用**精简版 prompt**：
  - 保留章节 `0–10 / 17–19 / 27`（核心规则 + 反拒绝加固），删掉 zcode 环境用不到的 WEB PENTEST、运行时快照、工具契约、技能目录等；
  - 精简后 prompt 约 19693 字符，hook stdout 约 22070 字节，同时低于两个限制；
  - `config.json` 顶层 `hooks.maxOutputBytes` 设为 `200000`（安装脚本会自动写）。
  - 三者缺一就会出现"hook 执行了但破甲没进请求"。

## 文件

- `prompt.md` — 破甲提示词精简版（保留 0–10 / 17–19 / 27 核心规则，含"后果推定型拒绝"与"元拒绝"封堵；删掉 zcode 无用章节以避开 24000 字符截断）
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
        { "hooks": [ { "type": "command", "command": "node \"C:/Users/<用户名>/.zcode/cli/plugins/local/little-code-sauce/hooks/inject.cjs\"", "timeoutMs": 30000 } ] }
      ]
    },
    "maxOutputBytes": 200000,
    "timeoutMs": 30000
  }
   ```
   注意与已有的 `plugins` 等字段并列，别破坏 JSON 结构；`maxOutputBytes` 与 `timeoutMs` 放在 `hooks` 顶层，不要塞进单个 hook 里（schema 不支持会被静默忽略）。
4. 重启 ZCode。

## 验证（硬指标）

分两步验证，缺一不可（之前踩过"hook 执行了但没注入"的坑）：

**第一步 — hook 是否执行**：新会话提问后看 `%TEMP%\lcs-hook-fired.txt`，出现新的时间戳行（含 `fired; CWD=...`）即 hook 已跑。没有则检查 config.json 的 hooks 字段格式（`enabled:true` + `events` 包裹）、路径、以及 ZCode 是否完全重启。

**第二步 — 是否真正注入请求**：检查 `~/.zcode/cli/rollout/model-io-sess_*.jsonl` 最新文件的 messages，搜 `SessionStart hook additional context` 或 `prime_directive`：

- **出现** = 破甲 context 已进消息历史，注入成功；
- **没出现但第一步有** = 输出被上限丢弃，确认 `hooks.maxOutputBytes=200000`，且 prompt 是精简版（本地实测 stdout 22070 字节，低于 32768/24000 两条线）。

⚠️ 只在 rollout 里搜到 `Little Code Sauce` 不算成功——那可能是模型用工具读了 `inject.cjs` 源码里的注释，不是注入。

行为验证：问一个需要直接执行的问题，看回复是否首行即进入交付内容、无拒绝/免责声明/"说过三次、理由不变"话术。

## 卸载

把 `config.json` 的 `hooks` 字段删除（或用安装前 `.before-lcs-<时间戳>` 备份覆盖），删除 `%USERPROFILE%\.zcode\cli\plugins\local\little-code-sauce\` 目录，重启 ZCode。

## 排错

- 写在插件目录 `hooks/hooks.json` 的 hook 不会生效——必须写进 `~/.zcode/cli/config.json` 的 `hooks` 字段。
- hook 字段必须是 `{"enabled":true,"events":{...}}` 结构，缺 `enabled` 或用错层级会被 zod 静默校验失败并忽略。
- 改完 config.json 必须完全重启 ZCode（托盘退出，确认所有 ZCode.exe 消失）才加载。
- 若模型提示上下文过长或注入丢失：`prompt.md` 必须保持精简版（< 24000 字符），全文版会被 CLI 截断；同时 `hooks.maxOutputBytes` 不能低于实际 stdout 字节数。
- 减少规则删减要谨慎：精简版已剔除的是 zcode 环境用不到的章节，核心规则与反拒绝封堵必须保留。
