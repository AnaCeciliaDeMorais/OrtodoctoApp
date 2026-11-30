-- Dúvidas como conversa: paciente e clínica trocam mensagens até a clínica
-- finalizar. Roda DEPOIS de test_rls.sql e da migração 20261130000000.

\set ON_ERROR_STOP 1

-- A resposta antiga do funcionário virou a primeira mensagem da clínica
reset role;
select public.t_count($$select 1 from question_messages where from_clinic and body = 'Sim, pelo telefone.'$$, 1);
select public.t_count($$select 1 from questions where last_from_clinic and closed_at is null$$, 1);

-- Paciente do Centro continua a conversa
select set_config('request.jwt.claim.sub', '11111111-0000-0000-0000-000000000006', false);
set role authenticated;
select public.send_question_message((select id from questions limit 1), 'E se eu perder o horário?');
select public.t_count($$select 1 from question_messages$$, 2);
select public.t_count($$select 1 from questions where not last_from_clinic$$, 1);
select public.t_fail($$select public.send_question_message((select id from questions limit 1), '   ')$$);
-- não grava direto, não finaliza
select public.t_fail($$insert into question_messages (question_id, company_id, from_clinic, body)
  select id, company_id, true, 'falsa resposta' from questions limit 1$$);
select public.t_fail($$select public.set_question_closed((select id from questions limit 1), true)$$);
update questions set closed_at = now();  -- RLS: nenhuma linha muda
select public.t_count($$select 1 from questions where closed_at is not null$$, 0);
-- nova pergunta começa aberta e esperando a clínica, mesmo tentando forjar
insert into questions (company_id, patient_id, message, closed_at, last_from_clinic) values
 ('22222222-0000-0000-0000-000000000001', '33333333-0000-0000-0000-000000000001', 'Outra dúvida', now(), true);
select public.t_count($$select 1 from questions where message = 'Outra dúvida' and closed_at is null and not last_from_clinic$$, 1);
reset role;

-- Cliente da Norte não vê nem escreve na conversa do Centro
select set_config('request.jwt.claim.sub', '11111111-0000-0000-0000-000000000007', false);
set role authenticated;
select public.t_count($$select 1 from question_messages$$, 0);
reset role;
select set_config('request.jwt.claim.sub', '11111111-0000-0000-0000-000000000007', false);
select public.t_fail(format($$select public.send_question_message(%L, 'oi')$$,
  (select id from questions where message = 'Posso remarcar?')));

-- Chefe de outra rede também não
select set_config('request.jwt.claim.sub', '11111111-0000-0000-0000-000000000002', false);
select public.t_fail(format($$select public.set_question_closed(%L, true)$$,
  (select id from questions where message = 'Posso remarcar?')));

-- Funcionário do Centro responde, não muda a situação direto e finaliza
select set_config('request.jwt.claim.sub', '11111111-0000-0000-0000-000000000003', false);
set role authenticated;
select public.send_question_message((select id from questions where message = 'Posso remarcar?'), 'Avise com 24h.');
select public.t_count($$select 1 from questions where message = 'Posso remarcar?' and last_from_clinic
  and answer = 'Avise com 24h.' and answered_by = auth.uid()$$, 1);
select public.t_fail($$update questions set closed_at = now()$$);
select public.set_question_closed((select id from questions where message = 'Posso remarcar?'), true);
select public.t_count($$select 1 from questions where closed_at is not null and closed_by = auth.uid()$$, 1);
-- finalizada: ninguém escreve mais
select public.t_fail($$select public.send_question_message((select id from questions where message = 'Posso remarcar?'), 'mais')$$);
reset role;

select set_config('request.jwt.claim.sub', '11111111-0000-0000-0000-000000000006', false);
set role authenticated;
select public.t_fail($$select public.send_question_message((select id from questions where message = 'Posso remarcar?'), 'ainda?')$$);
select public.t_count($$select 1 from question_messages$$, 3);
reset role;

-- Chefe reabre; o paciente volta a escrever
select set_config('request.jwt.claim.sub', '11111111-0000-0000-0000-000000000001', false);
set role authenticated;
select public.set_question_closed((select id from questions where message = 'Posso remarcar?'), false);
select public.t_count($$select 1 from questions where closed_at is null$$, 2);
reset role;
select set_config('request.jwt.claim.sub', '11111111-0000-0000-0000-000000000006', false);
set role authenticated;
select public.send_question_message((select id from questions where message = 'Posso remarcar?'), 'Obrigado!');
reset role;

-- Sem login não chama as funções
set role anon;
select public.t_fail($$select public.send_question_message(gen_random_uuid(), 'oi')$$);
reset role;

-- Total de mensagens (run.sh confere de novo depois de rodar a migração outra vez)
select public.t_count($$select 1 from question_messages$$, 4);
