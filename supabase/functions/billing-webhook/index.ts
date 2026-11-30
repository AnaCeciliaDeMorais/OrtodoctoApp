// Avisos do Asaas sobre a assinatura do app (pagamento criado, pago, atrasado,
// assinatura cancelada). Cada pagamento confirmado libera mais 1 mês (ou 1 ano)
// a partir do vencimento daquela fatura.
//
// No Asaas: Integrações > Webhooks > URL
//   https://<projeto>.supabase.co/functions/v1/billing-webhook
//   Token de autenticação = segredo ASAAS_WEBHOOK_TOKEN
//   Eventos: cobranças (PAYMENT_*) e assinaturas (SUBSCRIPTION_*).
// Deploy: supabase functions deploy billing-webhook --no-verify-jwt

import { addCycle, Cycle } from "../_shared/asaas.ts";
import { adminClient, json } from "../_shared/http.ts";

type Payment = {
  id: string;
  subscription?: string;
  value?: number;
  status?: string;
  dueDate?: string;
  paymentDate?: string | null;
  clientPaymentDate?: string | null;
  confirmedDate?: string | null;
  invoiceUrl?: string;
};

const admin = adminClient();

const PAID = new Set(["PAYMENT_CONFIRMED", "PAYMENT_RECEIVED", "PAYMENT_RECEIVED_IN_CASH"]);

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("ok");
  const expected = Deno.env.get("ASAAS_WEBHOOK_TOKEN");
  if (!expected || req.headers.get("asaas-access-token") !== expected) {
    return json({ error: "unauthorized" }, 401);
  }
  try {
    const body = await req.json() as {
      event?: string;
      payment?: Payment;
      subscription?: { id: string };
    };
    const event = body.event ?? "";
    if (body.payment) await onPayment(event, body.payment);
    else if (event.startsWith("SUBSCRIPTION_") && body.subscription) {
      await onSubscription(event, body.subscription.id);
    }
    return json({ ok: true });
  } catch (error) {
    // Erro 500 faz o Asaas tentar de novo mais tarde.
    console.error("billing-webhook", error);
    return json({ error: "erro ao processar" }, 500);
  }
});

async function findSub(providerSubId: string) {
  const { data, error } = await admin
    .from("subscriptions").select("owner_id, status, paid_until, cycle, provider_sub_id")
    .eq("provider_sub_id", providerSubId).maybeSingle();
  if (error) throw error;
  return data as {
    owner_id: string;
    status: string;
    paid_until: string | null;
    cycle: Cycle | null;
    provider_sub_id: string;
  } | null;
}

async function onPayment(event: string, p: Payment) {
  if (!p.subscription) return; // cobrança avulsa, não é da assinatura
  const sub = await findSub(p.subscription);
  if (!sub) {
    console.warn("assinatura desconhecida", p.subscription, event);
    return;
  }

  const paid = PAID.has(event);
  await admin.from("subscription_payments").upsert({
    id: p.id,
    owner_id: sub.owner_id,
    value: p.value ?? null,
    status: p.status ?? event,
    due_date: p.dueDate ?? null,
    paid_at: paid ? (p.paymentDate ?? p.clientPaymentDate ?? p.confirmedDate ?? null) : null,
    invoice_url: p.invoiceUrl ?? null,
    updated_at: new Date().toISOString(),
  });

  const update: Record<string, unknown> = {};
  if (paid && p.dueDate) {
    const until = addCycle(p.dueDate, sub.cycle ?? "monthly");
    if (!sub.paid_until || until > sub.paid_until) update.paid_until = until;
    if (sub.status !== "free") update.status = "active";
    update.invoice_url = null;
  } else if (event === "PAYMENT_OVERDUE") {
    if (sub.status !== "free") update.status = "overdue";
    update.invoice_url = p.invoiceUrl ?? null;
  } else if (event === "PAYMENT_CREATED" || event === "PAYMENT_UPDATED") {
    if (p.status === "PENDING" || p.status === "OVERDUE") update.invoice_url = p.invoiceUrl ?? null;
  }
  if (Object.keys(update).length === 0) return;
  const { error } = await admin.from("subscriptions").update(update).eq("owner_id", sub.owner_id);
  if (error) throw error;
}

async function onSubscription(event: string, providerSubId: string) {
  if (event !== "SUBSCRIPTION_DELETED" && event !== "SUBSCRIPTION_INACTIVATED") return;
  const sub = await findSub(providerSubId);
  if (!sub) return;
  // O acesso continua até o fim do período já pago (paid_until).
  const { error } = await admin.from("subscriptions").update({
    status: sub.status === "free" ? "free" : "canceled",
    provider_sub_id: null,
    invoice_url: null,
  }).eq("owner_id", sub.owner_id);
  if (error) throw error;
}
