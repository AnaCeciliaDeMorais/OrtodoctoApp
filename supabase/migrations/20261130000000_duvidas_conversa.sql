-- =============================================================================
-- 30/11/2026 — Dúvidas viram conversa
-- Cada dúvida do paciente vira uma troca de mensagens com a clínica. Enquanto a
-- clínica não finaliza, paciente e clínica podem continuar escrevendo. A clínica
-- (chefe ou funcionário da empresa) finaliza a dúvida e pode reabrir depois.
-- Rodar uma vez no SQL Editor do Supabase (pode rodar de novo sem problema).
-- =============================================================================

begin;

-- Situação da conversa na própria dúvida --------------------------------------
alter table public.questions
  add column if not exists closed_at        timestamptz,
  add column if not exists closed_by        uuid references public.profiles (id) on delete set null,
  add column if not exists last_message_at  timestamptz not null default now(),
  add column if not exists last_from_clinic boolean not null default false;

-- Mensagens da conversa (a primeira mensagem é a própria questions.message) ----
create table if not exists public.question_messages (
  id           uuid primary key default gen_random_uuid(),
  question_id  uuid not null references public.questions (id) on delete cascade,
  company_id   uuid not null references public.companies (id) on delete cascade,
  author_id    uuid references public.profiles (id) on delete set null,
  from_clinic  boolean not null,
  body         text not null check (length(trim(body)) > 0),
  created_at   timestamptz not null default now()
);
create index if not exists question_messages_question_idx
  on public.question_messages (question_id, created_at);

alter table public.question_messages enable row level security;

-- Ler: a equipe da empresa ou o paciente que fez a pergunta. Gravar só pelas
-- funções abaixo (nenhuma policy de insert/update/delete).
drop policy if exists question_messages_select on public.question_messages;
create policy question_messages_select on public.question_messages for select to authenticated
  using (
    public.can_manage(company_id)
    or exists (select 1 from public.questions q
                where q.id = question_id and q.author_id = auth.uid())
  );

-- Respostas antigas (campo "answer") viram a primeira mensagem da clínica.
insert into public.question_messages (question_id, company_id, author_id, from_clinic, body, created_at)
select q.id, q.company_id, q.answered_by, true, q.answer, coalesce(q.answered_at, q.created_at)
  from public.questions q
 where q.answer is not null and length(trim(q.answer)) > 0
   and not exists (select 1 from public.question_messages m where m.question_id = q.id);

update public.questions q
   set last_message_at  = coalesce(
         (select max(m.created_at) from public.question_messages m where m.question_id = q.id),
         q.created_at),
       last_from_clinic = coalesce(
         (select m.from_clinic from public.question_messages m
           where m.question_id = q.id order by m.created_at desc limit 1),
         false);

-- Proteção: situação da conversa só muda pelas funções abaixo -----------------
create or replace function public.questions_guard()
returns trigger
language plpgsql set search_path = public as $$
begin
  -- Chave de serviço, funções SECURITY DEFINER e exclusões em cascata passam direto.
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.answer := null; new.answered_by := null; new.answered_at := null;
    new.closed_at := null; new.closed_by := null;
    new.last_message_at := now(); new.last_from_clinic := false;
    return new;
  end if;
  if new.message <> old.message or new.author_id is distinct from old.author_id
     or new.patient_id <> old.patient_id or new.company_id <> old.company_id then
    raise exception 'A pergunta não pode ser alterada.' using errcode = '42501';
  end if;
  if new.closed_at is distinct from old.closed_at or new.closed_by is distinct from old.closed_by
     or new.last_message_at is distinct from old.last_message_at
     or new.last_from_clinic is distinct from old.last_from_clinic then
    raise exception 'Use as opções da conversa para responder ou finalizar.' using errcode = '42501';
  end if;
  if new.answer is distinct from old.answer then
    new.answered_by := auth.uid();
    new.answered_at := now();
  end if;
  return new;
end;
$$;

-- Enviar mensagem na conversa (paciente que perguntou ou equipe da empresa) ----
create or replace function public.send_question_message(p_question_id uuid, p_body text)
returns public.question_messages
language plpgsql security definer set search_path = public as $$
declare
  v_body   text := trim(coalesce(p_body, ''));
  v_q      public.questions;
  v_clinic boolean;
  v_row    public.question_messages;
begin
  if auth.uid() is null then
    raise exception 'Faça login novamente.' using errcode = '42501';
  end if;
  select * into v_q from questions where id = p_question_id for update;
  if not found then
    raise exception 'Dúvida não encontrada.' using errcode = 'P0002';
  end if;

  v_clinic := public.can_manage(v_q.company_id);
  if not v_clinic and v_q.author_id is distinct from auth.uid() then
    raise exception 'Você não tem acesso a esta dúvida.' using errcode = '42501';
  end if;
  if v_q.closed_at is not null then
    raise exception 'Esta dúvida foi finalizada pela clínica.' using errcode = '42501';
  end if;
  if v_body = '' then
    raise exception 'Escreva a mensagem.' using errcode = '22023';
  end if;
  if length(v_body) > 4000 then
    raise exception 'Mensagem muito longa (máximo 4000 caracteres).' using errcode = '22023';
  end if;

  insert into question_messages (question_id, company_id, author_id, from_clinic, body)
  values (v_q.id, v_q.company_id, auth.uid(), v_clinic, v_body)
  returning * into v_row;

  update questions
     set last_message_at  = v_row.created_at,
         last_from_clinic = v_clinic,
         -- "answer" guarda a última resposta da clínica (compatibilidade).
         answer      = case when v_clinic then v_body      else answer end,
         answered_by = case when v_clinic then auth.uid()  else answered_by end,
         answered_at = case when v_clinic then v_row.created_at else answered_at end
   where id = v_q.id;

  return v_row;
end;
$$;

-- Finalizar (p_closed = true) ou reabrir (false): só a equipe da empresa -------
create or replace function public.set_question_closed(p_question_id uuid, p_closed boolean)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_company uuid;
begin
  select company_id into v_company from questions where id = p_question_id;
  if not found then
    raise exception 'Dúvida não encontrada.' using errcode = 'P0002';
  end if;
  if not public.can_manage(v_company) then
    raise exception 'Só a clínica pode finalizar a dúvida.' using errcode = '42501';
  end if;
  update questions
     set closed_at = case when p_closed then now() else null end,
         closed_by = case when p_closed then auth.uid() else null end
   where id = p_question_id;
end;
$$;

revoke all on function public.send_question_message(uuid, text) from public, anon;
grant execute on function public.send_question_message(uuid, text) to authenticated;
revoke all on function public.set_question_closed(uuid, boolean) from public, anon;
grant execute on function public.set_question_closed(uuid, boolean) to authenticated;
grant select on public.question_messages to authenticated;

commit;
