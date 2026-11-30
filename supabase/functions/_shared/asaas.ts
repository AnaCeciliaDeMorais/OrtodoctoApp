// Acesso à API do Asaas (cobrança da assinatura do app).
// Segredos: ASAAS_API_KEY (chave da conta Asaas da Ortodoctor) e, opcional,
// ASAAS_API_URL (padrão produção; para testes use https://api-sandbox.asaas.com/v3).

import { HttpError } from "./http.ts";

const BASE = (Deno.env.get("ASAAS_API_URL") ?? "https://api.asaas.com/v3").replace(/\/$/, "");

export async function asaas<T = Record<string, unknown>>(
  method: "GET" | "POST" | "DELETE",
  path: string,
  body?: unknown,
): Promise<T> {
  const key = Deno.env.get("ASAAS_API_KEY");
  if (!key) throw new HttpError("Cobrança ainda não configurada. Tente mais tarde.", 503);
  const res = await fetch(`${BASE}${path}`, {
    method,
    headers: {
      "access_token": key,
      "Content-Type": "application/json",
      "User-Agent": "Ortodoctor",
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    const msg = (data as { errors?: { description?: string }[] })?.errors?.[0]?.description;
    console.error("asaas", method, path, res.status, JSON.stringify(data));
    throw new HttpError(msg ?? "Não foi possível falar com o sistema de cobrança.", 502);
  }
  return data as T;
}

export type Cycle = "monthly" | "yearly";

/** Valor da assinatura: 1ª clínica + clínicas a mais do mesmo gestor. */
export function priceFor(cycle: Cycle, companies: number): number {
  const n = (k: string, d: number) => Number(Deno.env.get(k) ?? d);
  const first = cycle === "yearly" ? n("PRICE_YEARLY", 1150) : n("PRICE_MONTHLY", 115);
  const extra = cycle === "yearly" ? n("PRICE_YEARLY_EXTRA", 790) : n("PRICE_MONTHLY_EXTRA", 79);
  return first + extra * Math.max(0, companies - 1);
}

/** Data (AAAA-MM-DD) somada de 1 mês ou 1 ano. */
export function addCycle(date: string, cycle: Cycle): string {
  const [y, m, d] = date.split("-").map(Number);
  const months = cycle === "yearly" ? 12 : 1;
  const target = new Date(Date.UTC(y, m - 1 + months, 1));
  const last = new Date(Date.UTC(target.getUTCFullYear(), target.getUTCMonth() + 1, 0)).getUTCDate();
  target.setUTCDate(Math.min(d, last));
  return target.toISOString().slice(0, 10);
}

export function today(): string {
  // Data de Brasília.
  return new Date(Date.now() - 3 * 3600 * 1000).toISOString().slice(0, 10);
}
