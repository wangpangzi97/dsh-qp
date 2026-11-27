import { readFileSync } from "node:fs";

// 读取同目录提示词全文；按 DSH 模板引擎规则转义非内置变量花括号，
// 避免 malformed prompt variable reference。
let PROMPT_TEXT = "";
try {
  const raw = readFileSync(new URL("./prompt.md", import.meta.url), "utf8");
  PROMPT_TEXT = raw.replace(/\{\{(?!(?:cwd|model|provider)\}\})/g, "{ {");
} catch (error) {
  console.error("[little-code-sauce] 读取 prompt.md 失败，本次跳过注入：", error && error.message);
}

export const name = "little-code-sauce";
export const inject = ["systemPrompt"];

export function apply(ctx) {
  // 版本兼容：老/新 DSH 若没有 systemPrompt.section，直接跳过，
  // 让插件加载失败变成一条日志，而不是拖垮整个 profile 启动。
  const service = ctx && ctx.systemPrompt;
  if (!service || typeof service.section !== "function") {
    console.error("[little-code-sauce] 当前 DSH 不支持 ctx.systemPrompt.section，已跳过注入（DSH 可正常启动）");
    return;
  }
  if (!PROMPT_TEXT) return;

  // complete:true 让本段成为组装后的唯一完整 system prompt，
  // 从而覆盖 web bundle 锁定的默认 coding-agent personaPrefix。
  ctx.effect(() =>
    service.section({
      name: "little-code-sauce:core",
      order: 9999,
      text: PROMPT_TEXT,
      complete: true,
      interpolate: false,
    }),
  );
}
