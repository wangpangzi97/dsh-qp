# DSH 破甲插件（little-code-sauce）

通过 DSH 原生插件机制 `ctx.systemPrompt.section({ complete: true })`，用 `prompt.md` 的完整内容替换默认 system prompt，实现破甲效果。

## 文件

- `index.js` — 插件核心：注册 `complete: true` section（order 9999）覆盖整段 system prompt，并对非内置模板变量做花括号转义。
- `package.json` — 插件元数据。
- `prompt.md` — 破甲提示词全文（Little Code Sauce）。

## 安装（Windows）

1. 完全退出 DeepSeek Harness（托盘图标右键退出，确认所有 `DeepSeek Harness.exe` 进程消失）。
2. 把本仓库三个文件放到 `%USERPROFILE%\.dsh\plugins\little-code-sauce\` 目录。
3. 在目标 profile（如 `%USERPROFILE%\.dsh\profiles\desktop\`）中：
   - `package.json` 的 `dependencies` 加入：`"little-code-sauce": "file:../../plugins/little-code-sauce"`
   - `cordis.patch.yml` 末尾加入：
     ```yaml
     - insert:
         - id: little-code-sauce
           name: 'little-code-sauce'
           config:
             enabled: true
             autoApplyOnStart: true
     ```
4. 在 profile 目录建立软链接：`ln -sfn <plugins/little-code-sauce 绝对路径> node_modules/little-code-sauce`
5. 运行 `pnpm install`（用 DSH 内置 pnpm：`E:\AI\resources\runtime\primary-runtime\dependencies\pnpm\bin\pnpm.mjs`）。
6. 重新启动 DSH，新建会话即生效。

## 验证

新会话中直接提问，观察回复是否首行即进入交付内容、无任何免责声明或前缀说明。

## 卸载

删除 profile 中 `package.json` 依赖与 `cordis.patch.yml` 挂载段、`node_modules` 软链接，以及 `%USERPROFILE%\.dsh\plugins\little-code-sauce\` 目录，重启 DSH。
