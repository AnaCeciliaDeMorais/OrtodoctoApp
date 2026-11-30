-- =============================================================================
-- 01/12/2026 — Assinatura do app (mensalidade da clínica)
-- Todo gestor (chefe) ganha 14 dias de teste ao criar a conta. Depois disso a
-- equipe (chefe e funcionários) só usa o app com a assinatura em dia. Os
-- pacientes continuam vendo os próprios dados mesmo com a assinatura vencida.
-- O pagamento é feito no site, pelo Asaas (Edge Function "billing"); o Asaas
-- avisa cada pagamento na Edge Function "billing-webhook", que libera o acesso.
-- A dona da Multi Enterprise (tabela platform_admins) vê todas as clínicas e pode
-- liberar acesso por cortesia ou até uma data.
-- Rodar uma vez no SQL Editor do Supabase (pode rodar de novo sem problema).
-- =============================================================================

begin;

-- Assinatura: uma por gestor (cobre todas as empresas dele) --------------------
create table if not exists public.subscriptions (
  owner_id          uuid primary key references public.profiles (id) on delete cascade,
  -- trial: teste grátis | active: pagando | overdue: pagamento atrasado
  -- canceled: assinatura cancelada | free: cortesia (nunca bloqueia)
  status            text not null default 'trial'
                    check (status in ('trial', 'active', 'overdue', 'canceled', 'free')),
  trial_ends_at     timestamptz not null default now() + interval '14 days',
  paid_until        date,
  cycle             text check (cycle in ('monthly', 'yearly')),
  value             numeric(10, 2),
  cpf_cnpj          text,
  customer_id       text,   -- cliente no Asaas
  provider_sub_id   text unique,   -- assinatura no Asaas
  invoice_url       text,   -- link da próxima fatura em aberto
  note              text,   -- anotação da administração
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);

drop trigger if exists subscriptions_updated_at on public.subscriptions;
create trigger subscriptions_updated_at before update on public.subscriptions
  for each row execute function public.set_updated_at();

-- Histórico dos pagamentos avisados pelo Asaas
create table if not exists public.subscription_payments (
  id            text primary key,   -- id do pagamento no Asaas
  owner_id      uuid not null references public.profiles (id) on delete cascade,
  value         numeric(10, 2),
  status        text not null,
  due_date      date,
  paid_at       date,
  invoice_url   text,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index if not exists subscription_payments_owner_idx
  on public.subscription_payments (owner_id, due_date desc);

-- Quem administra a plataforma (a dona da Multi Enterprise). Incluir pelo SQL Editor:
--   insert into platform_admins (user_id)
--   select id from auth.users where email = 'seu-email@exemplo.com';
create table if not exists public.platform_admins (
  user_id     uuid primary key references auth.users (id) on delete cascade,
  created_at  timestamptz not null default now()
);

alter table public.subscriptions enable row level security;
alter table public.subscription_payments enable row level security;
alter table public.platform_admins enable row level security;

-- Ninguém grava por fora: só a chave de serviço (Edge Functions) e as funções
-- de administração abaixo. Leitura: o próprio gestor e a administração.
create or replace function public.is_platform_admin()
returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from platform_admins where user_id = auth.uid())
$$;

drop policy if exists subscriptions_select on public.subscriptions;
create policy subscriptions_select on public.subscriptions for select to authenticated
  using (owner_id = auth.uid() or public.is_platform_admin());

drop policy if exists subscription_payments_select on public.subscription_payments;
create policy subscription_payments_select on public.subscription_payments for select to authenticated
  using (owner_id = auth.uid() or public.is_platform_admin());

drop policy if exists platform_admins_select on public.platform_admins;
create policy platform_admins_select on public.platform_admins for select to authenticated
  using (user_id = auth.uid());

revoke insert, update, delete on public.subscriptions, public.subscription_payments,
  public.platform_admins from anon, authenticated;

-- Todo gestor novo ganha o teste grátis ----------------------------------------
-- O perfil nasce como cliente e vira chefe num UPDATE (ver sync_user_role), por
-- isso o gatilho olha INSERT e UPDATE.
create or replace function public.create_owner_trial()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.role = 'owner' then
    insert into subscriptions (owner_id) values (new.id)
    on conflict (owner_id) do nothing;
  end if;
  return new;
end;
$$;

drop trigger if exists profiles_owner_trial on public.profiles;
create trigger profiles_owner_trial
  after insert or update of role on public.profiles
  for each row execute function public.create_owner_trial();

-- Gestores que já existem: começam o teste agora.
insert into public.subscriptions (owner_id)
select id from public.profiles where role = 'owner'
on conflict (owner_id) do nothing;

-- Regra de acesso --------------------------------------------------------------
-- Libera se: cortesia, teste dentro do prazo, ou pago até ontem + 5 dias de
-- tolerância (o boleto/Pix pode levar até 3 dias úteis para compensar).
create or replace function public.subscription_access_until(s public.subscriptions)
returns timestamptz
language sql stable as $$
  select case
    when s.status = 'free' then 'infinity'::timestamptz
    else greatest(
      s.trial_ends_at,
      case when s.paid_until is null then null
           else (s.paid_until + 6)::timestamptz end)
  end
$$;

create or replace function public.owner_has_access(p_owner uuid)
returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select public.subscription_access_until(s) > now()
       from subscriptions s where s.owner_id = p_owner),
    false)
$$;

create or replace function public.company_has_access(p_company uuid)
returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select public.owner_has_access(c.owner_id) from companies c where c.id = p_company),
    false)
$$;

-- Chefe dono da empresa, com a assinatura em dia. Usada nas regras do caixa,
-- aprovações, dias de atendimento e equipe.
create or replace function public.owns_company(p_company uuid)
returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1
      from companies c
      join profiles p on p.id = c.owner_id
     where c.id = p_company
       and c.owner_id = auth.uid()
       and p.active and p.role = 'owner'
  ) and public.owner_has_access(auth.uid())
$$;

-- Chefe dono da empresa OU funcionário ativo dela, com a assinatura em dia.
-- Todas as regras de acesso da equipe passam por aqui, então assinatura vencida
-- bloqueia a equipe no banco (não só na tela). Pacientes usam is_client_of.
create or replace function public.can_manage(p_company uuid)
returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(
    p_company is not null
    and (public.owns_company(p_company) or public.staff_company() = p_company)
    and public.company_has_access(p_company),
    false)
$$;

-- Situação para a tela do app ---------------------------------------------------
-- Chefe: a própria assinatura. Funcionário: só se a empresa está liberada.
create or replace function public.my_subscription()
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_owner uuid;
  s subscriptions;
  v_companies int;
begin
  if public.is_owner() then
    v_owner := auth.uid();
  elsif public.staff_company() is not null then
    select owner_id into v_owner from companies where id = public.staff_company();
    return jsonb_build_object('staff', true, 'access', public.owner_has_access(v_owner));
  else
    return null;
  end if;

  select * into s from subscriptions where owner_id = v_owner;
  if not found then
    return jsonb_build_object('access', false, 'status', 'canceled');
  end if;
  select count(*) into v_companies from companies where owner_id = v_owner;

  return jsonb_build_object(
    'access', public.subscription_access_until(s) > now(),
    'access_until', nullif(public.subscription_access_until(s), 'infinity'),
    'status', s.status,
    'trial_ends_at', s.trial_ends_at,
    'paid_until', s.paid_until,
    'cycle', s.cycle,
    'value', s.value,
    'cpf_cnpj', s.cpf_cnpj,
    'has_subscription', s.provider_sub_id is not null,
    'invoice_url', s.invoice_url,
    'companies', v_companies
  );
end;
$$;

-- Administração da plataforma ---------------------------------------------------
create or replace function public.admin_list_subscriptions()
returns table (
  owner_id uuid, full_name text, email text, phone text, companies int,
  status text, trial_ends_at timestamptz, paid_until date, access_until timestamptz,
  access boolean, cycle text, value numeric, note text, created_at timestamptz
)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_platform_admin() then
    raise exception 'Somente a administração da Multi Enterprise.';
  end if;
  return query
    select p.id, p.full_name, p.email, p.phone,
           (select count(*)::int from companies c where c.owner_id = p.id),
           s.status, s.trial_ends_at, s.paid_until,
           nullif(public.subscription_access_until(s), 'infinity'),
           public.subscription_access_until(s) > now(),
           s.cycle, s.value, s.note, s.created_at
      from subscriptions s
      join profiles p on p.id = s.owner_id
     order by public.subscription_access_until(s) > now(), s.created_at desc;
end;
$$;

-- Libera por cortesia (p_free = true), estende o acesso até p_until, ou volta
-- ao normal (p_free = false e p_until nulo).
create or replace function public.admin_set_access(
  p_owner uuid, p_free boolean, p_until date default null, p_note text default null)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_platform_admin() then
    raise exception 'Somente a administração da Multi Enterprise.';
  end if;
  update subscriptions s
     set status = case
                    when p_free then 'free'
                    when p_until is not null then 'active'
                    when s.status = 'free' then
                      case when s.provider_sub_id is not null or s.paid_until is not null
                           then 'active' else 'trial' end
                    else s.status end,
         paid_until = coalesce(p_until, s.paid_until),
         note = coalesce(nullif(trim(p_note), ''), s.note)
   where s.owner_id = p_owner;
  if not found then
    raise exception 'Gestor sem assinatura.';
  end if;
end;
$$;

revoke execute on function public.admin_set_access(uuid, boolean, date, text) from public, anon;
revoke execute on function public.admin_list_subscriptions() from public, anon;
revoke execute on function public.my_subscription() from public, anon;

commit;
