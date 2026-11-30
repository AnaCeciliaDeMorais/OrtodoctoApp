-- =============================================================================
-- 30/11/2026 — Avisos aos clientes criados pela equipe
-- O gestor e os funcionários da empresa criam avisos para um cliente com
-- título (nome do aviso), data do aviso e observação. O cliente vê o aviso no
-- Início do app a partir da data escolhida (fica visível por 30 dias).
-- Quem edita e exclui: gestor e funcionários da empresa. O cliente só vê os
-- dele.
--
-- Rodar uma vez no SQL Editor do Supabase (pode rodar de novo sem problema).
-- =============================================================================

begin;

create table if not exists public.client_notices (
  id           uuid primary key default gen_random_uuid(),
  company_id   uuid not null references public.companies (id) on delete cascade,
  patient_id   uuid not null references public.patients (id) on delete cascade,
  title        text not null check (length(trim(title)) between 1 and 80),
  notice_date  date not null,
  note         text check (note is null or length(note) <= 1000),
  created_by   uuid default auth.uid() references public.profiles (id) on delete set null,
  created_at   timestamptz not null default now()
);
create index if not exists client_notices_patient_idx
  on public.client_notices (patient_id, notice_date desc);
create index if not exists client_notices_company_idx
  on public.client_notices (company_id, notice_date desc);

-- O cliente precisa ser da mesma empresa do aviso; textos sem espaços nas pontas.
create or replace function public.client_notices_check()
returns trigger
language plpgsql set search_path = public as $$
begin
  if not exists (
    select 1 from patients where id = new.patient_id and company_id = new.company_id
  ) then
    raise exception 'O cliente não pertence a esta empresa.' using errcode = '23514';
  end if;
  new.title := trim(new.title);
  new.note := nullif(trim(coalesce(new.note, '')), '');
  return new;
end;
$$;

drop trigger if exists client_notices_check on public.client_notices;
create trigger client_notices_check before insert or update on public.client_notices
  for each row execute function public.client_notices_check();

alter table public.client_notices enable row level security;

-- Equipe da empresa vê todos; cliente vê os da própria ficha que já chegaram
-- na data (1 dia de folga por causa do fuso; o app confere o dia exato).
drop policy if exists client_notices_select on public.client_notices;
create policy client_notices_select on public.client_notices for select to authenticated
  using (
    public.can_manage(company_id)
    or (
      notice_date <= current_date + 1
      and exists (select 1 from patients p where p.id = patient_id and p.user_id = auth.uid() and p.active)
    )
  );

drop policy if exists client_notices_write on public.client_notices;
create policy client_notices_write on public.client_notices for all to authenticated
  using (public.can_manage(company_id)) with check (public.can_manage(company_id));

grant select, insert, update, delete on public.client_notices to authenticated;

commit;
