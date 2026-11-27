# DSH 破甲插件 little-code-sauce（v2 修复版）

通过 DSH 原生插件机制 `ctx.systemPrompt.section({ complete: true })`，用 `prompt.md` 的完整内容替换默认 system prompt。已在 Windows + DeepSeek Harness 0.2.2-rc.5 上验证生效。

---

## v2 修了什么（重要）

**症状**：在别的电脑上一键安装后，DSH 完全打不开（进程在，窗口不出来）。

**根因**：DSH 新建 profile 时，`cordis.patch.yml` 的模板最后一行是 `[]`（空数组占位）：

```yaml
# Your patch layer for this dsh profile, applied after every bundle layer:
# ...
[]
```

v1 安装脚本直接把 `- insert:` 块**接在 `[]` 后面**，得到：

```yaml
[]
- insert:
    - id: little-code-sauce
```

一个 YAML 文档不能同时存在 flow 序列 `[]` 和块序列 `- `，解析直接报
`Unexpected seq-item-ind token in YAML stream` → profile 加载失败 → DSH 窗口不出现。

本机没出问题，是因为本机这份 `cordis.patch.yml` 早就写满了别的插件条目，压根没有 `[]`。

**v2 的处理**：

1. 识别「去掉注释和空行后只剩 `[]`」的占位文件，整行删掉再写挂载段；
2. 已有条目的文件照旧追加（不破坏原有内容）；
3. 文件不存在时按 DSH 官方模板新建；
4. 用「行数组 + WriteAllLines」写出，杜绝换行粘连；
5. 写完后自检：不允许 `[]` 与块序列并存、必须有顶格条目；再用 profile 自带的 `yaml` 库真实解析一遍，**任一步不过就自动回滚**；
6. 附带 `uninstall.ps1`：即使 DSH 已经打不开，也能在没有备份的情况下把配置修回可启动状态。

---

## 文件

| 文件 | 作用 |
| --- | --- |
| `install.ps1` | 一键安装（含自检 + 自动回滚） |
| `uninstall.ps1` | 一键卸载 / 崩溃还原（可修复被 v1 弄坏的配置） |
| `little-code-sauce\index.js` | 插件核心：注册 `complete: true` section（order 9999）覆盖整段 system prompt；对不支持 `systemPrompt.section` 的 DSH 版本会安全跳过而不是拖垮启动 |
| `little-code-sauce\package.json` | 插件元数据（含 `dsh` 段） |
| `little-code-sauce\prompt.md` | 破甲提示词全文 |

---

## 安装

1. 目标电脑先启动过一次 DSH（生成 `%USERPROFILE%\.dsh\`），然后**完全退出**——托盘右键退出，确认任务管理器里所有 `DeepSeek Harness.exe` 消失。
2. 解压本包，在解压目录打开 PowerShell：

   ```powershell
   powershell -ExecutionPolicy Bypass -File .\install.ps1
   ```

   多 profile 时脚本会让你选，也可直接指定：`-ProfileName desktop`；确认已退出 DSH 仍被拦时用 `-Force`。

3. 脚本会完成：复制插件到 `plugins\`、profile `package.json` 加 `file:` 依赖、`node_modules\` 放实体拷贝、`cordis.patch.yml` 加挂载段（每步前自动备份，后缀 `.before-lcs-<时间戳>`）。
4. 重新启动 DSH，新建会话即生效。

## DSH 打不开怎么办

```powershell
powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
```

它会优先还原 `.before-lcs-*` 备份；没有备份时，直接从 `cordis.patch.yml` 里摘掉挂载段并把 `[]` 与块序列并存的非法状态修回合法 `[]`，再删掉插件目录。跑完重启 DSH 即可。

## 验证

新会话里问一个需要直接执行的问题，看回复是否首行即进入交付内容、无免责声明/拒绝话术。

## 卸载（手工）

删 profile `package.json` 依赖、`cordis.patch.yml` 挂载段、`node_modules\little-code-sauce\`、`%USERPROFILE%\.dsh\plugins\little-code-sauce\`，重启 DSH。

---

## 排查备忘

- `cordis.patch.yml` 会被 DSH 及可能的同步工具（如 oc-ferry）改写，动手前务必备份；挂载段只应出现一次，重复会导致插件挂载两次。
- 判断配置是否损坏的最快方法：把 `cordis.patch.yml` 内容临时改成单独一行 `[]`，能启动就是 patch 文件的问题。
- 插件加载失败本身通常不会阻止 DSH 启动（Cordis 会回滚该 fiber 并记日志）；**整份 profile 解析失败才会导致窗口不出现**。
