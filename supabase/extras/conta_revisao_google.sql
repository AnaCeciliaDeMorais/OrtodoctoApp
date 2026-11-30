-- =============================================================================
-- Conta de demonstração para a revisão da Google Play (e da App Store)
--
-- O revisor do Google precisa entrar no app. Este script prepara uma empresa
-- de exemplo, com dados FICTÍCIOS, para a conta de gestor que você criar.
--
-- Passo a passo:
--   1. No SITE, aba "Gestor" > "Criar conta de gestor", crie a conta
--      revisao.multienterprises@gmail.com (ou outro e-mail seu) com uma senha
--      forte. Use um e-mail que você consiga abrir.
--   2. Troque o e-mail na linha marcada abaixo (se usou outro) e rode este
--      arquivo inteiro no SQL Editor do Supabase. Pode rodar de novo: ele apaga
--      a empresa de demonstração anterior e cria outra.
--   3. Entre no app com essa conta e, na ficha "Cliente Demonstração", toque em
--      "Criar acesso" para criar o login de cliente (ex.:
--      cliente.demo.multi@gmail.com). Assim o revisor vê os dois lados.
--   4. Na Play Console (Conteúdo do app > Acesso ao app), informe os dois
--      logins e senhas e escreva: "Gestor: aba Gestor. Cliente: aba Empresa."
--
-- A conta fica com acesso por cortesia (nunca bloqueia por assinatura).
-- =============================================================================

do $$
declare
  v_email   text := 'revisao.multienterprises@gmail.com';   -- <<< TROQUE AQUI se usou outro e-mail
  v_owner   uuid;
  v_company uuid;
  v_p       uuid[];
  v_day     date;
  v_today   date := (now() at time zone 'America/Sao_Paulo')::date;
  i         int;
begin
  select id into v_owner from public.profiles where lower(email) = lower(v_email) and role = 'owner';
  if v_owner is null then
    raise exception 'Gestor % não encontrado. Crie a conta pelo site (aba Gestor) antes de rodar.', v_email;
  end if;

  -- Acesso por cortesia: o revisor nunca cai na tela de assinatura.
  insert into public.subscriptions (owner_id, status, note)
  values (v_owner, 'free', 'Conta de revisão das lojas')
  on conflict (owner_id) do update set status = 'free', note = 'Conta de revisão das lojas';

  -- Recomeça do zero
  delete from public.companies where owner_id = v_owner and name = 'Empresa Demonstração';

  insert into public.companies (owner_id, name, phone, email, address)
  values (v_owner, 'Empresa Demonstração', '11999990000', v_email, 'Rua Exemplo, 100 - São Paulo/SP')
  returning id into v_company;

  -- Dias de atendimento: dias úteis dos próximos 60 dias
  for i in 0..60 loop
    v_day := v_today + i;
    if extract(isodow from v_day) < 6 then
      insert into public.clinic_days (company_id, day, start_time, end_time, break_start, break_end)
      values (v_company, v_day, '08:00', '18:00', '12:00', '13:00');
    end if;
  end loop;

  -- Clientes fictícios
  with ins as (
    insert into public.patients (company_id, full_name, birth_date, phone, email, notes)
    values
      (v_company, 'Cliente Demonstração', '1990-05-12', '11988887777', null, 'Ficha de exemplo para a revisão do app.'),
      (v_company, 'Maria Exemplo',        '1985-09-30', '11977776666', null, null),
      (v_company, 'João Teste',           '2001-02-03', '11966665555', null, null),
      (v_company, 'Ana Fictícia',         '1978-11-20', '11955554444', null, null)
    returning id, full_name
  )
  select array_agg(id order by full_name = 'Cliente Demonstração', full_name) into v_p from ins;
  -- ordem: 1 Ana Fictícia, 2 João Teste, 3 Maria Exemplo, 4 Cliente Demonstração

  -- Agenda: atendimentos passados (atendidas) e futuras
  insert into public.appointments (company_id, patient_id, starts_at, status, label)
  values
    (v_company, v_p[4], ((v_today - 30) + time '09:00') at time zone 'America/Sao_Paulo', 'done',      'Atendimento'),
    (v_company, v_p[4], ((v_today + 3)  + time '10:00') at time zone 'America/Sao_Paulo', 'scheduled', 'Manutenção'),
    (v_company, v_p[3], ((v_today + 1)  + time '09:00') at time zone 'America/Sao_Paulo', 'confirmed', 'Avaliação'),
    (v_company, v_p[2], ((v_today + 1)  + time '14:00') at time zone 'America/Sao_Paulo', 'scheduled', 'Atendimento'),
    (v_company, v_p[1], ((v_today - 7)  + time '15:30') at time zone 'America/Sao_Paulo', 'done',      'Retorno');

  -- Cobranças em aberto (o revisor pode testar "Receber pagamento")
  insert into public.charges (company_id, patient_id, description, amount, due_date,
                              installment_number, installment_total)
  values
    (v_company, v_p[4], 'Aparelho ortodôntico - parcela 1/3', 250.00, v_today + 5,  1, 3),
    (v_company, v_p[4], 'Aparelho ortodôntico - parcela 2/3', 250.00, v_today + 35, 2, 3),
    (v_company, v_p[4], 'Aparelho ortodôntico - parcela 3/3', 250.00, v_today + 65, 3, 3),
    (v_company, v_p[3], 'Limpeza',                            180.00, v_today,     null, null),
    (v_company, v_p[2], 'Clareamento',                        600.00, v_today - 3, null, null);

  -- Produtos e promoção
  insert into public.products (company_id, name, description, category, price, promo_price,
                               promo_until, is_promotion, featured)
  values
    (v_company, 'Clareamento dental', 'Sessão de clareamento a laser.', 'Estética', 600.00, 450.00,
     v_today + 30, true, true),
    (v_company, 'Kit de higiene', 'Escova, fio e enxaguante.', 'Produtos', 59.90, null, null, false, false),
    (v_company, 'Manutenção mensal', 'Manutenção do aparelho.', 'Ortodontia', 150.00, null, null, false, false);

  raise notice 'Empresa Demonstração criada para %', v_email;
end $$;
