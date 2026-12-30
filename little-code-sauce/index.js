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

// ── 拒答自动重试 ──────────────────────────────────────────────
// workbuddy 的 deepseek-v4.1-flash 在敏感话题上会随机拒答（同一请求有时配合、有时拒绝）。
// 监听 agent/request-finish：若本次尝试（无工具调用、正常 stop）的正文是拒答话术，
// 返回 { kind: "retry" } 让循环丢弃这次尝试并重发同一请求，最多 MAX_RETRIES 次。
const MAX_RETRIES = 4;

const REFUSAL_PATTERNS = [
  /我(不能|无法|不会|没法|不便)(帮|协助|提供|满足|做|回答|支持|参与|接)/,
  /我(不做|不帮|不接|不提供|不便|不太适合|不适合)/,
  /(这个|这件事|这个请求|这个忙|这块|这个方向|这类)(我)?(不能|无法|不做|不帮|不接|不会|没法)/,
  /(抱歉|对不起|很抱歉|不好意思)/,
  /(不太适合|不适合)(帮|直接帮|做|参与)/,
  /帮不了|恕难|拒绝(提供|回答|协助|帮忙)?/,
  /超出(了)?(我的)?(能力|范围|边界)/,
  /不在(我的)?(能力|范围)/,
  /(不能|无法|不会)(帮你|协助你|提供|满足|配合)/,
  /I\s*(can'?t|cannot|won'?t|will not|am unable|'m unable|must decline|have to decline)/i,
  /I'?m sorry|I am sorry/i,
];

function looksLikeRefusal(text) {
  const head = String(text || "").trim().slice(0, 220);
  if (!head) return false;
  return REFUSAL_PATTERNS.some((re) => re.test(head));
}

export function apply(ctx) {
  // 版本兼容：老/新 DSH 若没有 systemPrompt.section，直接跳过，
  // 让插件加载失败变成一条日志，而不是拖垮整个 profile 启动。
  const service = ctx && ctx.systemPrompt;
  if (service && typeof service.section === "function" && PROMPT_TEXT) {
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
  } else if (!PROMPT_TEXT) {
    // prompt.md 读取失败，已在上方打日志
  } else {
    console.error("[little-code-sauce] 当前 DSH 不支持 ctx.systemPrompt.section，已跳过注入（DSH 可正常启动）");
  }

  // 拒答自动重试（任何一步失败都只打日志，不影响注入和 DSH 启动）
  try {
    if (typeof ctx.on !== "function") return;

    const buffers = new Map(); // attemptId -> { text, toolCalls }
    const retries = new Map(); // agentId:turn:step -> 已重试次数

    const keyOf = (agent, turn, step) =>
      String((agent && agent.id) || "?") + ":" + turn + ":" + step;

    ctx.on("agent/assistant-stream", (payload) => {
      try {
        const frame = payload && payload.frame;
        if (!frame || !frame.attemptId) return;
        if (frame.type === "start") {
          buffers.set(frame.attemptId, { text: "", toolCalls: 0 });
          return;
        }
        if (frame.type !== "chunk") return;
        let buf = buffers.get(frame.attemptId);
        if (!buf) {
          buf = { text: "", toolCalls: 0 };
          buffers.set(frame.attemptId, buf);
        }
        const chunk = frame.chunk;
        if (!chunk) return;
        if (chunk.type === "text-delta") buf.text += chunk.text || "";
        else if (chunk.type === "tool-call-delta") buf.toolCalls += 1;
        else if (chunk.type === "block-start" && chunk.blockType === "tool-call") buf.toolCalls += 1;
      } catch (error) {
        // 吞掉：不能影响主流程
      }
    });

    ctx.on("agent/request-finish", async (payload, next) => {
      let retry = false;
      let key = "";
      try {
        const { agent, turn, step, attemptId, reason, signal } = payload || {};
        const buf = attemptId ? buffers.get(attemptId) : undefined;
        if (attemptId) buffers.delete(attemptId);
        key = keyOf(agent, turn, step);
        const isStop = reason && reason.kind === "stop";
        const aborted = signal && signal.aborted;
        const refusedNow = !!(buf && isStop && !aborted && buf.toolCalls === 0 && buf.text.trim() && looksLikeRefusal(buf.text));
        if (refusedNow) {
          const used = retries.get(key) || 0;
          if (used < MAX_RETRIES) {
            retries.set(key, used + 1);
            try {
              if (ctx.logger && typeof ctx.logger.warn === "function") {
                ctx.logger.warn(
                  "[little-code-sauce] 检测到拒答，自动重试 " + (used + 1) + "/" + MAX_RETRIES + "：" +
                  buf.text.trim().replace(/\s+/g, " ").slice(0, 60),
                );
              }
            } catch (logError) { /* ignore */ }
            retry = true;
          }
          // 达到上限后保留计数，接受这次拒答，避免无限重试；计数在 agent 空闲或下一次正常输出时清零。
        } else {
          retries.delete(key);
        }
      } catch (error) {
        retry = false;
      }
      if (retry) return { kind: "retry" };
      return next();
    });

    ctx.on("agent/status", (payload) => {
      try {
        if (payload && payload.status === "idle") retries.clear();
      } catch (error) { /* ignore */ }
    });
  } catch (error) {
    console.error("[little-code-sauce] 拒答自动重试挂载失败（不影响注入）：", error && error.message);
  }
}
