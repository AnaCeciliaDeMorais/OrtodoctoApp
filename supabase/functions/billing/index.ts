// Assinatura do app pelo gestor (chefe). Chamada só pela versão web do app:
// os apps das lojas não mostram preço nem botão de pagamento.
//
// Ações (corpo JSON, campo "action"):
//   checkout   cria (ou troca) a assinatura no Asaas e devolve o link da fatura
//   sync_value atualiza o valor quando o gestor cria ou exclui empresas
//   cancel     cancela a assinatura (o acesso vale até o fim do período pago)
//
// Segredos: ASAAS_API_KEY, ASAAS_API_URL (opcional), PRICE_MONTHLY,
//   PRICE_MONTHLY_EXTRA, PRICE_YEARLY, PRICE_YEARLY_EXTRA (opcionais).
// Deploy: supabase functions deploy billing --no-verify-jwt

import { asaas, Cycle, priceFor, today } from "../_shared/asaas.ts";
import {
  adminClient,
  corsHeaders,
  errorResponse,
  HttpError,
  json,
  requireUser,
  userClient,
} from "../_shared/http.ts";

type Body = Record<string, unknown>;
type Sub = {
  owner_id: string;
  status: string;
  trial_ends_at: string;
  paid_until: string | null;
  cycle: Cycle | null;
  value: number | null;
  cpf_cnpj: string | null;
  customer_id: string | null;
  provider_sub_id: string | null;
  invoice_url: string | null;
};

const admin = adminClient();

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  try {
    const body = (await req.json()) as Body;
    const owner = await requireOwner(req);
    switch (body.action) {
      case "checkout":
        return await checkout(owner, body);
      case "sync_value":
        return await syncValue(owner.id);
      case "cancel":
        return await cancel(owner.id);
      default:
        throw new HttpError("Ação inválida.");
    }
  } catch (error) {
    return errorResponse(error);
  }
});

/** Gestor ativo que chamou (mesmo com a assinatura vencida, para poder pagar). */
async function requireOwner(req: Request) {
  const user = await requireUser(userClient(req));
  const { data, error } = await admin
    .from("profiles").select("id, role, active, full_name, email, phone").eq("id", user.id).maybeSingle();
  if (error) throw error;
  if (!data || data.role !== "owner" || !data.active) {
    throw new HttpError("Somente o gestor pode cuidar da assinatura.", 403);
  }
  return data as { id: string; full_name: string; email: string | null; phone: string | null };
}

async function loadSub(ownerId: string): Promise<Sub> {
  const { data, error } = await admin.from("subscriptions").select().eq("owner_id", ownerId).maybeSingle();
  if (error) throw error;
  if (data) return data as Sub;
  const { data: created, error: e2 } = await admin
    .from("subscriptions").insert({ owner_id: ownerId, trial_ends_at: new Date().toISOString() })
    .select().single();
  if (e2) throw e2;
  return created as Sub;
}

async function countCompanies(ownerId: string) {
  const { count, error } = await admin
    .from("companies").select("id", { count: "exact", head: true }).eq("owner_id", ownerId);
  if (error) throw error;
  return Math.max(1, count ?? 0);
}

async function firstOpenInvoice(subId: string): Promise<string | null> {
  const res = await asaas<{ data: { invoiceUrl: string; status: string }[] }>(
    "GET", `/subscriptions/${subId}/payments?status=PENDING`,
  );
  const overdue = await asaas<{ data: { invoiceUrl: string; status: string }[] }>(
    "GET", `/subscriptions/${subId}/payments?status=OVERDUE`,
  );
  const open = [...(overdue.data ?? []), ...(res.data ?? [])];
  return open[0]?.invoiceUrl ?? null;
}

async function checkout(
  owner: { id: string; full_name: string; email: string | null; phone: string | null },
  body: Body,
) {
  const cycle: Cycle = body.cycle === "yearly" ? "yearly" : "monthly";
  const doc = String(body.cpf_cnpj ?? "").replace(/\D/g, "");
  if (doc.length !== 11 && doc.length !== 14) throw new HttpError("Informe um CPF ou CNPJ válido.");

  const sub = await loadSub(owner.id);
  if (sub.status === "free") throw new HttpError("Sua conta tem acesso liberado pela Multi Enterprises.");

  // Mesma assinatura ativa: só devolve a fatura em aberto.
  if (sub.provider_sub_id && sub.cycle === cycle && sub.status !== "canceled") {
    const url = (await firstOpenInvoice(sub.provider_sub_id)) ?? sub.invoice_url;
    if (url) await admin.from("subscriptions").update({ invoice_url: url }).eq("owner_id", owner.id);
    return json({ ok: true, invoice_url: url });
  }

  // Cliente no Asaas (um por gestor).
  let customerId = sub.customer_id;
  if (!customerId || sub.cpf_cnpj !== doc) {
    const customer = await asaas<{ id: string }>("POST", "/customers", {
      name: owner.full_name,
      cpfCnpj: doc,
      email: owner.email,
      mobilePhone: owner.phone ?? undefined,
      externalReference: owner.id,
      notificationDisabled: false,
    });
    customerId = customer.id;
  }

  // Troca de plano: encerra a assinatura anterior (faturas pendentes somem).
  if (sub.provider_sub_id) {
    try {
      await asaas("DELETE", `/subscriptions/${sub.provider_sub_id}`);
    } catch (e) {
      console.error("cancelar assinatura anterior", e);
    }
  }

  // 1º vencimento: fim do teste grátis ou do período já pago (o que vier depois).
  const trialEnd = sub.trial_ends_at.slice(0, 10);
  const candidates = [today(), trialEnd, sub.paid_until ?? ""].filter(Boolean).sort();
  const nextDueDate = candidates[candidates.length - 1];
  const value = priceFor(cycle, await countCompanies(owner.id));

  const created = await asaas<{ id: string }>("POST", "/subscriptions", {
    customer: customerId,
    billingType: "UNDEFINED", // o gestor escolhe Pix, boleto ou cartão na fatura
    value,
    nextDueDate,
    cycle: cycle === "yearly" ? "YEARLY" : "MONTHLY",
    description: "Assinatura Multi Enterprises",
    externalReference: owner.id,
  });
  const invoiceUrl = await firstOpenInvoice(created.id);

  const { error } = await admin.from("subscriptions").update({
    cycle,
    value,
    cpf_cnpj: doc,
    customer_id: customerId,
    provider_sub_id: created.id,
    invoice_url: invoiceUrl,
    status: sub.status === "canceled" ? "overdue" : sub.status,
  }).eq("owner_id", owner.id);
  if (error) throw error;
  return json({ ok: true, invoice_url: invoiceUrl, next_due_date: nextDueDate, value });
}

async function syncValue(ownerId: string) {
  const sub = await loadSub(ownerId);
  if (!sub.provider_sub_id || !sub.cycle || sub.status === "canceled") return json({ ok: true });
  const value = priceFor(sub.cycle, await countCompanies(ownerId));
  if (Number(sub.value) === value) return json({ ok: true, value });
  await asaas("POST", `/subscriptions/${sub.provider_sub_id}`, {
    value,
    updatePendingPayments: true,
  });
  await admin.from("subscriptions").update({ value }).eq("owner_id", ownerId);
  return json({ ok: true, value });
}

async function cancel(ownerId: string) {
  const sub = await loadSub(ownerId);
  if (sub.provider_sub_id) await asaas("DELETE", `/subscriptions/${sub.provider_sub_id}`);
  await admin.from("subscriptions").update({
    status: sub.status === "free" ? "free" : "canceled",
    provider_sub_id: null,
    invoice_url: null,
  }).eq("owner_id", ownerId);
  return json({ ok: true });
}

