# DSH 破甲插件（little-code-sauce）

通过 DSH 原生插件机制 `ctx.systemPrompt.section({ complete: true })`，用 `prompt.md` 的完整内容替换默认 system prompt，实现破甲效果。已在 Windows + DeepSeek Harness 上验证生效。

## 文件

- `index.js` — 插件核心：注册 `complete: true` section（order 9999）覆盖整段 system prompt，并对非内置模板变量做花括号转义。
- `package.json` — 插件元数据（含 `dsh` 段）。
- `prompt.md` — 破甲提示词全文（Little Code Sauce，含反拒绝加固）。
- `install.ps1` — 一键安装脚本（在压缩包里）。

## 安装到其它电脑（推荐：一键脚本）

1. 目标电脑先启动过一次 DSH（生成 `%USERPROFILE%\.dsh\` 配置目录），然后**完全退出** DSH——托盘图标右键退出，确认任务管理器里所有 `DeepSeek Harness.exe` 进程消失。
2. 解压 `little-code-sauce-破甲插件.zip`，解压后应看到 `install.ps1` 和 `little-code-sauce\` 文件夹。
3. 在解压目录打开 PowerShell，执行：

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\install.ps1
   ```

   若机器有多个 profile，脚本会列出让你选；也可直接指定：`-ProfileName desktop`。

4. 脚本会自动完成：复制插件到 `plugins\`、改 profile 的 `package.json` 依赖、在 `node_modules\` 放实体拷贝、在 `cordis.patch.yml` 加挂载段（每一步前自动备份）。
5. 重新启动 DSH，新建会话即生效。

## 手工安装步骤（不用脚本时）

假设 profile 为 `desktop`，配置根为 `%USERPROFILE%\.dsh\`：

1. 完全退出 DSH。
2. 把三个文件放到 `%USERPROFILE%\.dsh\plugins\little-code-sauce\`。
3. `%USERPROFILE%\.dsh\profiles\desktop\package.json` 的 `dependencies` 加入：
   `"little-code-sauce": "file:../../plugins/little-code-sauce"`
4. 把三个文件再复制一份到 `%USERPROFILE%\.dsh\profiles\desktop\node_modules\little-code-sauce\`（**实体目录拷贝**；也可由 `pnpm install` 从 `file:` 依赖自动生成，效果相同）。
5. `%USERPROFILE%\.dsh\profiles\desktop\cordis.patch.yml` 末尾加入：

   ```yaml
   - insert:
       - id: little-code-sauce
         name: 'little-code-sauce'
         config:
           enabled: true
           autoApplyOnStart: true
   ```

6. 重启 DSH，新建会话。

> 注意：`cordis.patch.yml` 由 DSH 与可能的同步工具（如 oc-ferry）共同改写，动手前先备份。加载段只要出现一次即可，重复会导致插件挂载两次。

## 验证

新会话中直接提问，观察回复是否首行即进入交付内容、无任何免责声明、拒绝或"说过三次/理由不变"一类话术。

## 卸载

删除 profile `package.json` 依赖、`cordis.patch.yml` 挂载段、`node_modules\little-code-sauce\` 目录，以及 `%USERPROFILE%\.dsh\plugins\little-code-sauce\`，重启 DSH。一键脚本改动前生成的 `.before-lcs-<时间戳>` 备份可用于回滚。
