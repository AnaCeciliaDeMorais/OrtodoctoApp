// Cria e remove logins (o app não tem a chave de serviço, por isso passa por aqui).
//
// Ações (corpo JSON, campo "action"):
//   register_owner        cadastro de chefe (RF.17); a conta nasce com 14 dias de teste
//   create_staff          chefe cria funcionário numa empresa dele (RF.2)
//   delete_staff          chefe exclui funcionário (RN.6)
//   create_client_access  chefe ou funcionário cria o login do cliente e liga à ficha
//   remove_client_access  tira o acesso do cliente
//   delete_my_account     a própria pessoa exclui a conta (exigência do Google e da Apple)
//
// Deploy: supabase functions deploy admin-users --no-verify-jwt
//   (o login é conferido aqui dentro; register_owner é chamado sem login)

import {
  adminClient,
  checkEmail,
  checkPassword,
  corsHeaders,
  errorResponse,
  HttpError,
  json,
  requireUser,
  userClient,
} from "../_shared/http.ts";
import { asaas } from "../_shared/asaas.ts";

type Body = Record<string, unknown>;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  try {
    const body = (await req.json()) as Body;
    switch (body.action) {
      case "register_owner":
        return await registerOwner(body);
      case "create_staff":
        return await createStaff(req, body);
      case "delete_staff":
        return await deleteStaff(req, body);
      case "create_client_access":
        return await createClientAccess(req, body);
      case "remove_client_access":
        return await removeClientAccess(req, body);
      case "delete_my_account":
        return await deleteMyAccount(req, body);
      default:
        throw new HttpError("Ação inválida.");
    }
  } catch (error) {
    return errorResponse(error);
  }
});

const admin = adminClient();

function text(v: unknown): string | null {
  const s = String(v ?? "").trim();
  return s ? s : null;
}

async function emailInUse(email: string) {
  const { data, error } = await admin.from("profiles").select("id, role").ilike("email", email).maybeSingle();
  if (error) throw error;
  return data as { id: string; role: string } | null;
}

function authError(error: { message?: string; code?: string }): never {
  const msg = error.message ?? "";
  if (error.code === "email_exists" || /already been registered|already exists/i.test(msg)) {
    throw new HttpError("Este e-mail já tem acesso ao app.");
  }
  if (error.code === "weak_password") throw new HttpError("Senha fraca.");
  throw new HttpError(msg || "Não foi possível criar o acesso.");
}

async function registerOwner(body: Body) {
  // Cadastro aberto: o teste grátis é criado pelo banco (create_owner_trial) e,
  // depois dele, a equipe só usa o app com a assinatura em dia.
  const email = checkEmail(body.email);
  const password = checkPassword(body.password);
  const fullName = text(body.full_name);
  if (!fullName) throw new HttpError("Informe o nome.");

  const { error } = await admin.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
    app_metadata: { role: "owner" },
    user_metadata: { full_name: fullName, phone: text(body.phone) },
  });
  if (error) authError(error);
  return json({ ok: true });
}

/** Confere que quem chamou é chefe ativo e dono da empresa. */
async function requireOwnerOf(req: Request, companyId: string) {
  const client = userClient(req);
  const user = await requireUser(client);
  const { data, error } = await client.rpc("owns_company", { p_company: companyId });
  if (error) throw error;
  if (!data) throw new HttpError("Somente o chefe da empresa pode fazer isso.", 403);
  return user;
}

async function createStaff(req: Request, body: Body) {
  const companyId = text(body.company_id);
  if (!companyId) throw new HttpError("Empresa não informada.");
  await requireOwnerOf(req, companyId);

  const email = checkEmail(body.email);
  const password = checkPassword(body.password);
  const fullName = text(body.full_name);
  if (!fullName) throw new HttpError("Informe o nome.");
  if (await emailInUse(email)) throw new HttpError("Este e-mail já tem acesso ao app.");

  const { data, error } = await admin.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
    app_metadata: { role: "staff", company_id: companyId },
    user_metadata: { full_name: fullName, phone: text(body.phone) },
  });
  if (error) authError(error);
  return json({ ok: true, user_id: data.user?.id });
}

async function deleteStaff(req: Request, body: Body) {
  const userId = text(body.user_id);
  if (!userId) throw new HttpError("Funcionário não informado.");
  const { data: target, error } = await admin
    .from("profiles").select("id, role, company_id").eq("id", userId).maybeSingle();
  if (error) throw error;
  if (!target || target.role !== "staff" || !target.company_id) {
    throw new HttpError("Funcionário não encontrado.", 404);
  }
  await requireOwnerOf(req, target.company_id);

  const { count } = await admin
    .from("cash_entries").select("id", { count: "exact", head: true }).eq("staff_id", userId);
  if ((count ?? 0) > 0) {
    throw new HttpError(
      "Este funcionário tem lançamentos no caixa. Desative o acesso para manter o histórico.",
    );
  }
  const { error: delError } = await admin.auth.admin.deleteUser(userId);
  if (delError) throw new HttpError(delError.message);
  return json({ ok: true });
}

/** Lê a ficha com a sessão de quem chamou e confere que ele gerencia a empresa. */
async function requireManagerOfPatient(req: Request, patientId: string) {
  const client = userClient(req);
  await requireUser(client);
  const { data: patient, error } = await client
    .from("patients").select("id, company_id, user_id, full_name").eq("id", patientId).maybeSingle();
  if (error) throw error;
  if (!patient) throw new HttpError("Cliente não encontrado.", 404);
  const { data: ok, error: e2 } = await client.rpc("can_manage", { p_company: patient.company_id });
  if (e2) throw e2;
  if (!ok) throw new HttpError("Sem permissão para este cliente.", 403);
  return patient as { id: string; company_id: string; user_id: string | null; full_name: string };
}

async function createClientAccess(req: Request, body: Body) {
  const patientId = text(body.patient_id);
  if (!patientId) throw new HttpError("Cliente não informado.");
  const patient = await requireManagerOfPatient(req, patientId);
  if (patient.user_id) throw new HttpError("Este cliente já tem acesso.");

  const email = checkEmail(body.email);
  let userId: string;
  let created = false;

  const existing = await emailInUse(email);
  if (existing) {
    // Mesmo cliente em outra empresa (ou responsável por mais de um paciente).
    if (existing.role !== "client") {
      throw new HttpError("Este e-mail pertence a um funcionário ou gestor.");
    }
    userId = existing.id;
  } else {
    const password = checkPassword(body.password);
    const { data, error } = await admin.auth.admin.createUser({
      email,
      password,
      email_confirm: true,
      app_metadata: { role: "client" },
      user_metadata: { full_name: patient.full_name },
    });
    if (error) authError(error);
    userId = data.user!.id;
    created = true;
  }

  const { error: linkError } = await admin
    .from("patients").update({ user_id: userId, email }).eq("id", patient.id);
  if (linkError) {
    // Não deixa login "solto" se a ficha não pôde ser ligada.
    if (created) await admin.auth.admin.deleteUser(userId);
    throw linkError;
  }
  return json({ ok: true, reused: !created });
}

async function removeClientAccess(req: Request, body: Body) {
  const patientId = text(body.patient_id);
  if (!patientId) throw new HttpError("Cliente não informado.");
  const patient = await requireManagerOfPatient(req, patientId);
  const userId = patient.user_id;
  if (!userId) return json({ ok: true });

  const { error } = await admin.from("patients").update({ user_id: null }).eq("id", patient.id);
  if (error) throw error;

  // Apaga o login se ele não estiver ligado a nenhuma outra ficha.
  const { count } = await admin
    .from("patients").select("id", { count: "exact", head: true }).eq("user_id", userId);
  const { data: profile } = await admin.from("profiles").select("role").eq("id", userId).maybeSingle();
  if ((count ?? 0) === 0 && profile?.role === "client") {
    // As dúvidas continuam na ficha (author_id vira nulo).
    const { error: delError } = await admin.auth.admin.deleteUser(userId);
    // A ficha já foi desligada; sem ficha o login não vê nada.
    if (delError) console.error("remove_client_access deleteUser", delError);
  }
  return json({ ok: true });
}

// ---------------------------------------------------------------------------
// Excluir a própria conta
//   paciente     : desliga o login das fichas e apaga o login. A ficha do paciente
//                  continua com a empresa (ela é a responsável pelos dados).
//   funcionário  : apaga o login. Se ele tem lançamentos no caixa (que a empresa
//                  precisa guardar), o login é bloqueado e os dados pessoais
//                  (nome, e-mail, telefone) são apagados do perfil.
//   gestor       : cancela a assinatura e apaga TUDO: empresas, fichas, agenda,
//                  caixa, arquivos, funcionários e logins de pacientes que só
//                  existiam nessas empresas.
// O app pede para digitar EXCLUIR antes de chamar.
// ---------------------------------------------------------------------------

async function deleteMyAccount(req: Request, body: Body) {
  if (String(body.confirm ?? "").trim().toUpperCase() !== "EXCLUIR") {
    throw new HttpError("Digite EXCLUIR para confirmar.");
  }
  const user = await requireUser(userClient(req));
  const { data: profile, error } = await admin
    .from("profiles").select("id, role").eq("id", user.id).maybeSingle();
  if (error) throw error;
  const role = profile?.role ?? user.app_metadata?.role;

  if (role === "owner") await deleteOwnerData(user.id);
  else if (role === "staff") {
    const { count } = await admin
      .from("cash_entries").select("id", { count: "exact", head: true }).eq("staff_id", user.id);
    if ((count ?? 0) > 0) {
      await anonymizeAndBlock(user.id);
      return json({ ok: true });
    }
  } else {
    const { error: e } = await admin.from("patients").update({ user_id: null }).eq("user_id", user.id);
    if (e) throw e;
  }

  const { error: delError } = await admin.auth.admin.deleteUser(user.id);
  if (delError) throw new HttpError(delError.message);
  return json({ ok: true });
}

/** Funcionário com histórico no caixa: some o dado pessoal, fica só o registro. */
async function anonymizeAndBlock(userId: string) {
  const { error } = await admin.from("profiles").update({
    full_name: "Conta excluída",
    email: null,
    phone: null,
    active: false,
  }).eq("id", userId);
  if (error) throw error;
  const { error: authErr } = await admin.auth.admin.updateUserById(userId, {
    email: `excluido-${userId}@conta-excluida.invalid`,
    email_confirm: true,
    user_metadata: { full_name: "Conta excluída" },
    ban_duration: "876000h",
  });
  if (authErr) throw new HttpError(authErr.message);
}

async function deleteOwnerData(ownerId: string) {
  // 1) Assinatura no Asaas (se houver) — não deixa cobrança rodando.
  const { data: sub } = await admin
    .from("subscriptions").select("provider_sub_id").eq("owner_id", ownerId).maybeSingle();
  if (sub?.provider_sub_id) {
    try {
      await asaas("DELETE", `/subscriptions/${sub.provider_sub_id}`);
    } catch (e) {
      console.error("delete_my_account: cancelar assinatura", e);
      throw new HttpError(
        "Não foi possível cancelar a assinatura agora. Tente de novo em alguns minutos.",
        502,
      );
    }
  }

  const { data: companies, error } = await admin.from("companies").select("id").eq("owner_id", ownerId);
  if (error) throw error;
  const companyIds = (companies ?? []).map((c) => c.id as string);
  if (companyIds.length === 0) return;

  // 2) Quem será apagado junto: funcionários e logins de pacientes dessas empresas.
  const { data: staff } = await admin
    .from("profiles").select("id").eq("role", "staff").in("company_id", companyIds);
  const { data: patients } = await admin
    .from("patients").select("user_id").in("company_id", companyIds).not("user_id", "is", null);
  const clientIds = [...new Set((patients ?? []).map((p) => p.user_id as string))];

  // 3) Arquivos (imagens de produtos e pasta dos pacientes).
  for (const id of companyIds) {
    await removeFolder("products", id);
    await removeFolder("patient-files", id);
  }

  // 4) Empresas: o banco apaga em cascata fichas, agenda, cobranças, caixa etc.
  const { error: delCompanies } = await admin.from("companies").delete().in("id", companyIds);
  if (delCompanies) throw delCompanies;

  // 5) Logins que ficaram sem uso.
  for (const s of staff ?? []) {
    const { error: e } = await admin.auth.admin.deleteUser(s.id as string);
    if (e) console.error("delete_my_account: funcionário", s.id, e);
  }
  for (const id of clientIds) {
    const { count } = await admin
      .from("patients").select("id", { count: "exact", head: true }).eq("user_id", id);
    if ((count ?? 0) > 0) continue; // paciente também é de outra empresa
    const { error: e } = await admin.auth.admin.deleteUser(id);
    if (e) console.error("delete_my_account: paciente", id, e);
  }
}

/** Apaga todos os arquivos de uma pasta (e subpastas) de um bucket. */
async function removeFolder(bucket: string, prefix: string) {
  const files: string[] = [];
  const walk = async (path: string) => {
    for (let offset = 0; ; offset += 1000) {
      const { data, error } = await admin.storage.from(bucket).list(path, { limit: 1000, offset });
      if (error) throw error;
      for (const item of data ?? []) {
        const full = `${path}/${item.name}`;
        if (item.id) files.push(full);
        else await walk(full); // pasta
      }
      if (!data || data.length < 1000) break;
    }
  };
  await walk(prefix);
  for (let i = 0; i < files.length; i += 100) {
    const { error } = await admin.storage.from(bucket).remove(files.slice(i, i + 100));
    if (error) throw error;
  }
}
