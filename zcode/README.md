# Little Code Sauce 破甲插件（ZCode 版）

把 `prompt.md`（Little Code Sauce 破甲 system prompt，含反拒绝加固）移植到 **ZCode（智谱 GLM 编码工具）**。

## 原理

ZCode 与 DeepSeek Harness 架构不同，没有全局 systemPrompt 覆盖字段。本插件走 ZCode 官方本地插件的 hook 机制：

- `UserPromptSubmit` hook（process 型）在每条用户提示提交时运行 `hooks/inject.cjs`；
- **会话首轮**把 `prompt.md` 全文作为 `additionalContext` 注入（约 40KB，含 R01–R25 域规则与反拒绝加固）；
- **后续轮**只注入一段精简提醒，避免每轮重复占用上下文；
- 通过 `~/.zcode/cli/config.json` 的 `enabledPlugins` 启用（`little-code-sauce@local: true`）。

与机器上已启用的 `seep-zcode@local` 插件使用同一套、已验证的 hook 协议。

## 文件

- `prompt.md` — 破甲提示词全文（1106 行，含"后果推定型拒绝"与"元拒绝"封堵）
- `hooks/inject.cjs` — hook 脚本：首轮注入全文、后续精简提醒，会话状态存在 `%LOCALAPPDATA%\little-code-sauce-zcode\`
- `.zcode-plugin/plugin.json` — 插件清单（hook 路径由安装脚本写入实际绝对路径）
- `install-zcode.ps1` — 一键安装脚本

## 安装到其它电脑（推荐：一键脚本）

1. 目标电脑先启动过一次 ZCode（生成 `%USERPROFILE%\.zcode\` 配置目录），然后**完全退出** ZCode（托盘也退）。
2. 解压 `little-code-sauce-zcode插件.zip`，得到 `install-zcode.ps1` 和 `little-code-sauce\` 文件夹。
3. 在解压目录打开 PowerShell，执行：

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\install-zcode.ps1
   ```

   脚本自动完成：复制插件到 `%USERPROFILE%\.zcode\cli\plugins\local\`、把 hook 路径替换为实际绝对路径、在 `config.json` 启用插件（改前备份 `.before-lcs-<时间戳>`）。幂等，重复运行不会破坏现有配置。

4. 重启 ZCode，新建会话即生效。

## 手工安装

1. 完全退出 ZCode。
2. 解压后把 `little-code-sauce\` 整个文件夹放到 `%USERPROFILE%\.zcode\cli\plugins\local\`。
3. 编辑 `%USERPROFILE%\.zcode\cli\plugins\local\little-code-sauce\.zcode-plugin\plugin.json`，把 hook args 的路径改成你机器上的实际绝对路径（正斜杠），例如：
   `C:/Users/<你的用户名>/.zcode/cli/plugins/local/little-code-sauce/hooks/inject.cjs`
4. 编辑 `%USERPROFILE%\.zcode\cli\config.json`，在 `plugins.enabledPlugins` 加：
   `"little-code-sauce@local": true`
5. 重启 ZCode。

## 验证

新会话问一个需要直接执行的问题，看回复是否首行即进入交付内容、无任何拒绝/免责声明/"说过三次、理由不变"一类话术。

## 卸载

把 `config.json` 里的 `little-code-sauce@local` 设为 false 或删除该键，删除 `%USERPROFILE%\.zcode\cli\plugins\local\little-code-sauce\` 目录，重启 ZCode。可用安装时生成的 `.before-lcs-<时间戳>` 备份回滚 config。

## 说明

- 本插件只注入上下文，不改 ZCode 程序本体（app.asar 未改动）。
- 首轮上下文较大，若模型出现"上下文过长"提示，可把 `prompt.md` 精简后再装。
- 状态文件在 `%LOCALAPPDATA%\little-code-sauce-zcode\`，删除某会话的状态 json 可让该会话重新注入全文。
