import * as fs from "node:fs";
import * as path from "node:path";
import * as os from "node:os";

interface BalanceInfo {
  currency: string;
  total_balance: string;
  granted_balance?: string;
  topped_up_balance?: string;
}

interface DeepSeekBalanceResponse {
  is_available?: boolean;
  balance_infos?: BalanceInfo[];
}

const STATUS_KEY = "deepseek-balance";

function getAgentDir(): string {
  return process.env.PI_CODING_AGENT_DIR || path.join(os.homedir(), ".pi", "agent");
}

function readJsonSafe(filePath: string): Record<string, any> | null {
  try {
    if (!fs.existsSync(filePath)) return null;
    const raw = fs.readFileSync(filePath, "utf-8");
    return JSON.parse(raw);
  } catch {
    return null;
  }
}

function resolveDeepSeekApiKey(): string | null {
  if (process.env.DEEPSEEK_API_KEY && process.env.DEEPSEEK_API_KEY.trim()) {
    return process.env.DEEPSEEK_API_KEY.trim();
  }

  const agentDir = getAgentDir();

  // Check auth.json
  const auth = readJsonSafe(path.join(agentDir, "auth.json"));
  if (auth) {
    const ds = auth.deepseek;
    if (typeof ds === "string" && ds.trim()) return ds.trim();
    if (ds && typeof ds === "object") {
      if (typeof ds.key === "string" && ds.key.trim()) return ds.key.trim();
      if (typeof ds.apiKey === "string" && ds.apiKey.trim()) return ds.apiKey.trim();
      if (typeof ds.access === "string" && ds.access.trim()) return ds.access.trim();
    }
  }

  // Check models.json
  const models = readJsonSafe(path.join(agentDir, "models.json"));
  const dsKey = models?.providers?.deepseek?.apiKey;
  if (typeof dsKey === "string" && dsKey.trim() && !dsKey.startsWith("$")) {
    return dsKey.trim();
  }

  return null;
}

async function fetchDeepSeekBalance(apiKey: string): Promise<{ amount: number; symbol: string } | null> {
  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 8000);
    const res = await fetch("https://api.deepseek.com/user/balance", {
      method: "GET",
      headers: {
        Authorization: `Bearer ${apiKey}`,
        Accept: "application/json",
      },
      signal: controller.signal,
    });
    clearTimeout(timer);

    if (!res.ok) return null;
    const data = (await res.json()) as DeepSeekBalanceResponse;
    const infos = data.balance_infos ?? [];
    if (infos.length === 0) return null;

    // Prefer CNY, fallback to first entry
    const preferred = infos.find((b) => b.currency?.toUpperCase() === "CNY") ?? infos[0];
    const amount = Number.parseFloat(preferred.total_balance);
    if (!Number.isFinite(amount)) return null;

    const symbol = preferred.currency?.toUpperCase() === "USD" ? "$" : "¥";
    return { amount, symbol };
  } catch {
    return null;
  }
}

function formatMoney(value: number, symbol: string, decimals: number): string {
  const clamped = Math.max(0, value);
  return `${symbol}${clamped.toFixed(decimals)}`;
}

export default function deepseekBalanceExtension(pi: any) {
  let currencySymbol = "¥";
  let currentBalance: number | null = null;
  let sessionStartBalance: number | null = null;
  let turnStartBalance: number | null = null;

  let sessionTokenCost = 0;
  let turnTokenCost = 0;

  function updateStatusBar(ctx: any) {
    if (currentBalance === null) {
      return;
    }

    const balanceDeltaSession =
      sessionStartBalance !== null ? Math.max(0, sessionStartBalance - currentBalance) : 0;
    const balanceDeltaTurn =
      turnStartBalance !== null ? Math.max(0, turnStartBalance - currentBalance) : 0;

    // Use authoritative balance delta when positive; fallback to token-level cost if balance API lags
    const sessionSpent = balanceDeltaSession > 0 ? balanceDeltaSession : sessionTokenCost;
    const turnSpent = balanceDeltaTurn > 0 ? balanceDeltaTurn : turnTokenCost;

    const text = `余额 ${formatMoney(currentBalance, currencySymbol, 2)} · 会话 ${formatMoney(
      sessionSpent,
      currencySymbol,
      3
    )} · 本轮 ${formatMoney(turnSpent, currencySymbol, 4)}`;

    ctx?.ui?.setStatus?.(STATUS_KEY, text);
  }

  async function refreshBalance(ctx: any, isSessionStart = false) {
    const apiKey = resolveDeepSeekApiKey();
    if (!apiKey) return;

    const res = await fetchDeepSeekBalance(apiKey);
    if (!res) return;

    currencySymbol = res.symbol;
    currentBalance = res.amount;
    if (isSessionStart || sessionStartBalance === null) {
      sessionStartBalance = res.amount;
    }
    if (turnStartBalance === null) {
      turnStartBalance = res.amount;
    }
    updateStatusBar(ctx);
  }

  pi.on("session_start", async (_event: any, ctx: any) => {
    sessionStartBalance = null;
    turnStartBalance = null;
    sessionTokenCost = 0;
    turnTokenCost = 0;
    await refreshBalance(ctx, true);
  });

  pi.on("agent_start", async (_event: any, ctx: any) => {
    turnTokenCost = 0;
    turnStartBalance = currentBalance;
    updateStatusBar(ctx);
  });

  pi.on("message_end", async (event: any, ctx: any) => {
    const msg = event?.message;
    if (msg?.role === "assistant") {
      const cost = Number(msg?.usage?.cost?.total ?? 0);
      if (Number.isFinite(cost) && cost > 0) {
        turnTokenCost += cost;
        sessionTokenCost += cost;
        updateStatusBar(ctx);
      }
    }
  });

  pi.on("turn_end", async (_event: any, ctx: any) => {
    await refreshBalance(ctx, false);
  });

  pi.on("agent_settled", async (_event: any, ctx: any) => {
    // Small delay so DeepSeek billing settles before querying final balance
    await new Promise((r) => setTimeout(r, 600));
    await refreshBalance(ctx, false);
  });

  pi.registerCommand("balance", {
    description: "刷新 DeepSeek 账户余额与会话消耗",
    handler: async (_args: string, ctx: any) => {
      await refreshBalance(ctx, false);
      if (currentBalance !== null) {
        ctx?.ui?.notify?.(`当前 DeepSeek 余额: ${currencySymbol}${currentBalance.toFixed(2)}`, "info");
      } else {
        ctx?.ui?.notify?.("未检测到 DeepSeek API Key 或余额查询失败", "warning");
      }
    },
  });
}
