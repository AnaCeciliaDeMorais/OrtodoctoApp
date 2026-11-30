-- =============================================================================
-- 30/11/2026 — Etiquetas de agendamento gerenciáveis
-- Cada empresa tem a própria lista de etiquetas (Consulta, Avaliação, ...).
-- O chefe (gestor) e os funcionários da empresa adicionam, renomeiam,
-- reordenam e excluem em
-- "Mais > Etiquetas de agendamento". O paciente só vê.
--
-- - Ao RENOMEAR uma etiqueta, os agendamentos da empresa que usavam o nome
--   antigo passam a mostrar o nome novo.
-- - Ao EXCLUIR uma etiqueta, os agendamentos que já a usavam continuam com o
--   nome gravado (histórico preservado); ela só deixa de aparecer como opção
--   para novos agendamentos.
--
-- Rodar uma vez no SQL Editor do Supabase (pode rodar de novo sem problema).
-- =============================================================================

begin;

create table if not exists public.appointment_labels (
  id          uuid primary key default gen_random_uuid(),
  company_id  uuid not null references public.companies (id) on delete cascade,
  name        text not null check (length(trim(name)) between 1 and 40),
  position    int not null default 0,
  created_at  timestamptz not null default now()
);
create unique index if not exists appointment_labels_company_name_idx
  on public.appointment_labels (company_id, lower(trim(name)));
create index if not exists appointment_labels_company_idx
  on public.appointment_labels (company_id, position);

-- Nome sempre sem espaços nas pontas.
create or replace function public.appointment_labels_trim()
returns trigger
language plpgsql as $$
begin
  new.name := trim(new.name);
  return new;
end;
$$;

drop trigger if exists appointment_labels_trim on public.appointment_labels;
create trigger appointment_labels_trim before insert or update on public.appointment_labels
  for each row execute function public.appointment_labels_trim();

-- Renomear: atualiza os agendamentos da mesma empresa que usavam o nome antigo.
-- SECURITY DEFINER para não depender da policy de appointments; só roda quando
-- o UPDATE na etiqueta já passou pelo RLS (chefe ou funcionário da empresa).
create or replace function public.appointment_labels_rename()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.name is distinct from old.name then
    update appointments
       set label = new.name
     where company_id = new.company_id
       and label = old.name;
  end if;
  return new;
end;
$$;

drop trigger if exists appointment_labels_rename on public.appointment_labels;
create trigger appointment_labels_rename after update of name on public.appointment_labels
  for each row execute function public.appointment_labels_rename();

-- Etiquetas padrão para uma empresa (usada nas empresas novas e nas atuais).
create or replace function public.seed_appointment_labels(p_company uuid)
returns void
language sql security definer set search_path = public as $$
  insert into appointment_labels (company_id, name, position)
  select p_company, l.name, l.pos
    from unnest(array['Consulta', 'Avaliação', 'Manutenção', 'Retorno', 'Urgência', 'Procedimento'])
         with ordinality as l(name, pos)
  on conflict do nothing;
$$;
revoke all on function public.seed_appointment_labels(uuid) from public, anon, authenticated;

create or replace function public.companies_seed_labels()
returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform public.seed_appointment_labels(new.id);
  return new;
end;
$$;

drop trigger if exists companies_seed_labels on public.companies;
create trigger companies_seed_labels after insert on public.companies
  for each row execute function public.companies_seed_labels();

-- Empresas que já existem e ainda não têm nenhuma etiqueta.
select public.seed_appointment_labels(c.id)
  from public.companies c
 where not exists (select 1 from public.appointment_labels l where l.company_id = c.id);

-- RLS: pacientes da empresa leem; chefe e funcionários da empresa alteram.
alter table public.appointment_labels enable row level security;

drop policy if exists appointment_labels_select on public.appointment_labels;
create policy appointment_labels_select on public.appointment_labels for select to authenticated
  using (public.can_manage(company_id) or public.is_client_of(company_id));

drop policy if exists appointment_labels_write on public.appointment_labels;
create policy appointment_labels_write on public.appointment_labels for all to authenticated
  using (public.can_manage(company_id)) with check (public.can_manage(company_id));

grant select, insert, update, delete on public.appointment_labels to authenticated;

commit;
