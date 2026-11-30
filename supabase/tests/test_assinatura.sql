-- Assinatura: teste grátis, bloqueio da equipe com a assinatura vencida,
-- paciente continua com acesso, cortesia e painel da administração.
-- Roda DEPOIS das outras migrações/testes e de 20261201000000_assinatura.sql.

\set ON_ERROR_STOP 1

-- Contagens de referência (como superusuário, sem RLS)
select count(*) as pac_chefe1 from patients p join companies c on c.id = p.company_id
 where c.owner_id = '11111111-0000-0000-0000-000000000001' \gset
select user_id as cliente from patients p join profiles pr on pr.id = p.user_id
 where pr.role = 'client'
   and p.company_id in (select id from companies where owner_id = '11111111-0000-0000-0000-000000000001')
 limit 1 \gset
select count(*) as pac_cliente, count(distinct company_id) as emp_cliente
  from patients where user_id = :'cliente' \gset

-- Gestores que já existiam ganharam o teste grátis
select public.t_count($$select 1 from subscriptions where status = 'trial'
  and trial_ends_at > now() + interval '13 days'$$, 2);

-- Gestor novo também ganha (perfil nasce cliente e vira chefe no UPDATE)
insert into auth.users (id, email, raw_app_meta_data, raw_user_meta_data) values
 ('11111111-0000-0000-0000-0000000000a1', 'novo@t.com', '{}', '{"full_name":"Chefe Novo"}');
update auth.users set raw_app_meta_data = '{"role":"owner"}'
 where id = '11111111-0000-0000-0000-0000000000a1';
select public.t_count($$select 1 from subscriptions
  where owner_id = '11111111-0000-0000-0000-0000000000a1' and status = 'trial'$$, 1);

-- Dentro do teste: chefe 1 e funcionário veem os clientes
select set_config('request.jwt.claim.sub', '11111111-0000-0000-0000-000000000001', false);
set role authenticated;
select public.t_count($$select 1 from patients$$, :pac_chefe1);
select public.t_count($$select 1 where (public.my_subscription() ->> 'access')::boolean$$, 1);
select public.t_count($$select 1 where public.my_subscription() ->> 'status' = 'trial'$$, 1);
-- o gestor não mexe na própria assinatura
select public.t_fail($$update subscriptions set status = 'free'$$);
select public.t_fail($$insert into platform_admins (user_id) values (auth.uid())$$);
select public.t_fail($$select * from public.admin_list_subscriptions()$$);
reset role;

-- Teste acabou e nada foi pago: equipe bloqueada
update subscriptions set trial_ends_at = now() - interval '1 day'
 where owner_id = '11111111-0000-0000-0000-000000000001';

select set_config('request.jwt.claim.sub', '11111111-0000-0000-0000-000000000001', false);
set role authenticated;
select public.t_count($$select 1 from patients$$, 0);
select public.t_count($$select 1 from appointments$$, 0);
select public.t_fail($$insert into patients (company_id, full_name)
  values ('22222222-0000-0000-0000-000000000001', 'Novo')$$);
select public.t_count($$select 1 where (public.my_subscription() ->> 'access')::boolean$$, 0);
select public.t_count($$select 1 from cash_entries$$, 0);
select public.t_count($$select 1 where public.owns_company('22222222-0000-0000-0000-000000000001')$$, 0);
-- mas continua vendo as próprias empresas (para assinar) e o próprio perfil
select public.t_count($$select 1 from companies$$, 2);
select public.t_count($$select 1 from profiles where id = auth.uid()$$, 1);
reset role;

-- funcionário da empresa bloqueada
select set_config('request.jwt.claim.sub', '11111111-0000-0000-0000-000000000003', false);
set role authenticated;
select public.t_count($$select 1 from patients$$, 0);
select public.t_count($$select 1 where public.my_subscription() = '{"staff": true, "access": false}'::jsonb$$, 1);
reset role;

-- paciente continua vendo os próprios dados
select set_config('request.jwt.claim.sub', :'cliente', false);
set role authenticated;
select public.t_count($$select 1 from patients where user_id = auth.uid()$$, :pac_cliente);
select public.t_count($$select 1 from companies$$, :emp_cliente);
reset role;

-- Pagamento confirmado (o webhook grava paid_until): libera de novo
update subscriptions set status = 'active', paid_until = current_date + 30
 where owner_id = '11111111-0000-0000-0000-000000000001';
select set_config('request.jwt.claim.sub', '11111111-0000-0000-0000-000000000003', false);
set role authenticated;
select public.t_count($$select 1 where (public.my_subscription() ->> 'access')::boolean$$, 1);
reset role;

-- Tolerância de 5 dias depois do vencimento
update subscriptions set paid_until = current_date - 5
 where owner_id = '11111111-0000-0000-0000-000000000001';
select public.t_count($$select 1 where public.owner_has_access('11111111-0000-0000-0000-000000000001')$$, 1);
update subscriptions set paid_until = current_date - 6
 where owner_id = '11111111-0000-0000-0000-000000000001';
select public.t_count($$select 1 where public.owner_has_access('11111111-0000-0000-0000-000000000001')$$, 0);

-- Administração: lista todos e libera por cortesia
insert into platform_admins (user_id) values ('11111111-0000-0000-0000-000000000002');
select set_config('request.jwt.claim.sub', '11111111-0000-0000-0000-000000000002', false);
set role authenticated;
select public.t_count($$select 1 from public.admin_list_subscriptions()$$, 3);
select public.t_count($$select 1 from subscriptions$$, 3);
select public.admin_set_access('11111111-0000-0000-0000-000000000001', true, null, 'Clínica parceira');
select public.t_count($$select 1 from public.admin_list_subscriptions()
  where owner_id = '11111111-0000-0000-0000-000000000001' and access and status = 'free'
    and note = 'Clínica parceira' and access_until is null$$, 1);
-- volta ao normal e libera até uma data
select public.admin_set_access('11111111-0000-0000-0000-000000000001', false, current_date + 10);
select public.t_count($$select 1 from subscriptions
  where owner_id = '11111111-0000-0000-0000-000000000001' and status = 'active'
    and paid_until = current_date + 10$$, 1);
reset role;

select set_config('request.jwt.claim.sub', '11111111-0000-0000-0000-000000000001', false);
set role authenticated;
select public.t_count($$select 1 from patients$$, :pac_chefe1);
reset role;

-- Sem login: nada
set role anon;
select public.t_fail($$select public.my_subscription()$$);
select public.t_count($$select 1 from subscriptions$$, 0);
reset role;

\echo '=== TESTES DA ASSINATURA PASSARAM ==='
