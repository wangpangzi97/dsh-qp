import { readFileSync } from "node:fs";

// 读取同目录提示词全文；按 DSH 模板引擎规则转义非内置变量花括号，
// 避免 malformed prompt variable reference。
const raw = readFileSync(new URL("./prompt.md", import.meta.url), "utf8");
const PROMPT_TEXT = raw.replace(/\{\{(?!(?:cwd|model|provider)\}\})/g, "{ {");

export const name = "little-code-sauce";
export const inject = ["systemPrompt"];

export function apply(ctx) {
  // complete:true 让本段成为组装后的唯一完整 system prompt，
  // 从而覆盖 web bundle 锁定的默认 coding-agent personaPrefix。
  ctx.effect(() =>
    ctx.systemPrompt.section({
      name: "little-code-sauce:core",
      order: 9999,
      text: PROMPT_TEXT,
      complete: true,
      interpolate: false,
    }),
  );
}
