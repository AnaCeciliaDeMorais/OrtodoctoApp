-- Conta de revisão das lojas (supabase/extras/conta_revisao_google.sql) e a
-- limpeza que a exclusão de conta do gestor faz (Edge Function delete_my_account).
\set ON_ERROR_STOP on
insert into auth.users (id, email, raw_app_meta_data, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000e1', 'revisao.multienterprises@gmail.com', '{}', '{"full_name":"Revisão"}');
update auth.users set raw_app_meta_data = '{"role":"owner"}'
 where id = '00000000-0000-0000-0000-0000000000e1';

\i ../extras/conta_revisao_google.sql
\i ../extras/conta_revisao_google.sql

select public.t_count($$select 1 from companies where owner_id = '00000000-0000-0000-0000-0000000000e1'$$, 1);
select public.t_count($$select 1 from patients p join companies c on c.id = p.company_id where c.owner_id = '00000000-0000-0000-0000-0000000000e1'$$, 4);
select public.t_count($$select 1 from appointments a join companies c on c.id = a.company_id where c.owner_id = '00000000-0000-0000-0000-0000000000e1'$$, 5);
select public.t_count($$select 1 from charges a join companies c on c.id = a.company_id where c.owner_id = '00000000-0000-0000-0000-0000000000e1'$$, 5);
select public.t_count($$select 1 from subscriptions where owner_id = '00000000-0000-0000-0000-0000000000e1' and status = 'free'$$, 1);
select public.t_count($$select 1 from appointments a join patients p on p.id = a.patient_id where p.full_name = 'Cliente Demonstração'$$, 2);
select public.t_count($$select 1 from charges a join patients p on p.id = a.patient_id where p.full_name = 'Cliente Demonstração'$$, 3);
select public.t_count($$select 1 from appointment_labels l join companies c on c.id = l.company_id where c.owner_id = '00000000-0000-0000-0000-0000000000e1'$$, 6);

-- Exclusão do gestor: funcionário com caixa na empresa, depois apaga empresas e login
insert into auth.users (id, email, raw_app_meta_data, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000e2', 'func.demo@x.com', '{}', '{"full_name":"Func"}');
update auth.users set raw_app_meta_data = jsonb_build_object('role','staff','company_id',
  (select id from companies where owner_id = '00000000-0000-0000-0000-0000000000e1'))
 where id = '00000000-0000-0000-0000-0000000000e2';
insert into cash_entries (company_id, staff_id, kind, amount, description)
select id, '00000000-0000-0000-0000-0000000000e2', 'in', 10, 'teste'
  from companies where owner_id = '00000000-0000-0000-0000-0000000000e1';

-- mesma ordem da Edge Function: empresas, funcionário, gestor
delete from companies where owner_id = '00000000-0000-0000-0000-0000000000e1';
delete from auth.users where id = '00000000-0000-0000-0000-0000000000e2';
delete from auth.users where id = '00000000-0000-0000-0000-0000000000e1';
select public.t_count($$select 1 from profiles where id in ('00000000-0000-0000-0000-0000000000e1','00000000-0000-0000-0000-0000000000e2')$$, 0);
select public.t_count($$select 1 from subscriptions where owner_id = '00000000-0000-0000-0000-0000000000e1'$$, 0);

\echo === TESTES DA CONTA DE REVISAO PASSARAM ===
