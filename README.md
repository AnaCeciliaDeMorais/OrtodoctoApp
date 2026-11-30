# Multi Enterprises (antigo Ortodoctor) v3

App e site (Flutter: Android, iOS e web) para clínicas com várias empresas, refeito do zero em 21/10/2026.
Backend: Supabase (Postgres + Auth + Storage + Edge Functions).

## Perfis de acesso

| Perfil | Como entra | O que faz |
| --- | --- | --- |
| **Chefe** (Staff Alfa) | Aba **Gestor** da tela de login (acesso separado) | Cria e gerencia várias empresas, cadastra/desativa/exclui funcionários, define os dias de atendimento, vê o caixa de todos (por empresa ou geral), aprova pagamentos e tira relatórios em PDF. Também usa agenda, clientes e produtos. |
| **Funcionário** (Staff Beta) | Aba **Clínica** | Trabalha em uma empresa só: agenda, clientes, cobranças, produtos/promoções, dúvidas e **somente o próprio caixa**. |
| **Cliente** | Aba **Clínica** | Vê as próprias consultas, pagamentos, boletos e documentos da sua pasta, produtos e promoções da clínica, avisos e envia dúvidas. Não agenda nem dá baixa sozinho. |

Conta de chefe só entra pela aba Gestor, e as outras só pela aba Clínica.

## O que tem em cada área

- **Agenda**: semana no topo, horários do dia conforme o horário da empresa ou os dias cadastrados pelo chefe; até N pacientes por horário (padrão 2, configurável por empresa); etiquetas e situação (agendado, confirmado, atendido, faltou, cancelado).
- **Clientes**: busca por nome/CPF/telefone, ficha com dados, consultas, financeiro e pasta; criar/remover acesso ao app; WhatsApp.
- **Cobranças**: avulsa ou parcelada; receber pagamento (entra no caixa de quem recebeu), estornar, cancelar; anexar o boleto (PDF ou imagem) direto na cobrança.
- **Pasta do paciente** (aba "Pasta" da ficha): a equipe anexa boletos e documentos (PDF, JPG ou PNG, até 10 MB), com título, vencimento e, se quiser, a cobrança a que o boleto pertence. O paciente vê e baixa os arquivos dele em **Pagamentos** (botão "Ver boleto" na cobrança e a lista "Boletos e documentos"). Os arquivos ficam num bucket privado do Supabase (`patient-files`, uma pasta por paciente): só a equipe da empresa e o próprio paciente abrem, por link temporário. A baixa do pagamento continua manual (receber pagamento).
- **Aprovação em duas etapas**: o funcionário recebe (etapa 1) e o chefe aprova (etapa 2). Os relatórios mostram quantos foram aprovados em duas etapas.
- **Caixa**: entradas e saídas por mês, PDF. Funcionário vê só o dele; chefe filtra por empresa (ou todas) e por pessoa.
- **Relatórios** (chefe): faturamento por mês, inadimplência, atendimentos por período e caixa por funcionário; uma empresa ou todas; PDF.
- **Produtos e promoções**: foto (galeria/câmera), preço, preço promocional com data limite, "fixar no topo"; promoções e fixados aparecem em destaque (carrossel e selo com % de desconto).
- **Dúvidas**: cliente pergunta e a dúvida vira uma conversa com a clínica (tocar na dúvida abre as mensagens e a situação: aguardando resposta, respondida ou finalizada). A equipe finaliza a dúvida quando terminar e pode reabrir.
- **Perfil**: nome, telefone, alterar senha, tema claro/escuro, sair. "Esqueci minha senha" com link que abre o app.

## Estrutura

```
lib/
  app/            app.dart (tela inicial por perfil), session.dart (usuário logado e empresa em uso)
  core/           config, tema, formatação, validação, erros, widgets comuns
  shared/models/  modelos (perfil, empresa, cliente, agendamento, cobrança, caixa, produto, dúvida)
  features/
    auth/         login (Clínica/Gestor), cadastro de gestor, nova senha
    home/         navegação por perfil, troca de empresa, menu "Mais"
    companies/    empresas, equipe, dias de atendimento
    schedule/     agenda
    patients/     clientes, ficha, cobranças
    cash/         caixa e PDF
    approvals/    aprovações do chefe
    reports/      relatórios e PDF
    products/     produtos e promoções
    questions/    dúvidas
    client/       telas do cliente
    profile/      perfil
supabase/
  migrations/     esquema completo do banco (um arquivo)
  functions/      admin-users (cria/remove logins), billing e billing-webhook (assinatura do app pelo Asaas)
  tests/          testes das regras de acesso num Postgres local
test/             testes das regras do app
```

## Como colocar no ar

### 1. Supabase

1. Crie um projeto em https://supabase.com (grátis) e anote a **URL** e a **chave publicável** (Project Settings > API).
2. **SQL Editor** > cole `supabase/migrations/20261021000000_esquema_inicial.sql` inteiro > **Run**. Ele cria tabelas, regras de acesso (RLS ligado em tudo), funções de pagamento, relatórios, o bucket público de fotos `products` e o bucket privado `patient-files` (pasta de cada paciente).
   Depois rode, na ordem, as atualizações da mesma pasta: `20261117000000_pagamentos_e_relatorio_vendas.sql`, `20261118000000_dados_do_paciente.sql`, `20261126000000_perfil_do_gestor.sql` (gestor e funcionário alteram o próprio nome e telefone em Meu perfil), `20261130000000_duvidas_conversa.sql` (dúvidas como conversa, com finalizar/reabrir), `20261130000001_etiquetas_de_agendamento.sql` (etiquetas de agendamento de cada empresa, gerenciadas pelo gestor e pelos funcionários em Mais > Etiquetas de agendamento) e `20261201000000_assinatura.sql` (assinatura do app: 14 dias grátis, depois a equipe só usa com a mensalidade em dia).
3. **Authentication > Sign In / Providers**: desligue **Allow new users to sign up** (os acessos são criados pelo app) e deixe **Confirm email** como preferir (os acessos criados pelo app já saem confirmados).
4. **Authentication > URL Configuration**: em *Redirect URLs* adicione `br.com.ortodoctor.app://reset-password` e o endereço do site (ex.: `https://app.ortodoctor.com.br`).
5. **Authentication > Policies/Password**: mínimo de 8 caracteres com dígitos e símbolos (o app já exige: 8+ caracteres, 1 número e 1 caractere especial).
6. Edge Function (precisa da CLI: https://supabase.com/docs/guides/cli):
   ```
   supabase login
   supabase link --project-ref <id-do-projeto>
   supabase functions deploy admin-users --no-verify-jwt
   supabase functions deploy billing --no-verify-jwt
   supabase functions deploy billing-webhook --no-verify-jwt
   ```
   Não há integração com banco ou gateway de boletos: o boleto é gerado onde a clínica preferir e anexado como arquivo na pasta do paciente.

### Assinatura do app (Asaas)

O gestor cria a conta no site (aba **Gestor** > **Criar conta de gestor**, só aparece na versão web), ganha 14 dias grátis e assina em **Mais > Assinatura**. O pagamento (Pix, boleto ou cartão) é feito na fatura do Asaas. Os apps das lojas não mostram preço nem botão de pagar, para seguir as regras da Apple e do Google.

1. Crie a conta da Multi Enterprises no Asaas (https://www.asaas.com) e gere a chave da API (Integrações > Chaves de API). Para testar antes, use o ambiente de testes (https://sandbox.asaas.com).
2. Grave os segredos:
   ```
   supabase secrets set ASAAS_API_KEY=<chave-da-api>
   supabase secrets set ASAAS_WEBHOOK_TOKEN=<uma-senha-longa-qualquer>
   # só no ambiente de testes:
   supabase secrets set ASAAS_API_URL=https://api-sandbox.asaas.com/v3
   # preços (opcionais; padrão 60, 25, 600 e 250):
   supabase secrets set PRICE_MONTHLY=60 PRICE_MONTHLY_EXTRA=25 PRICE_YEARLY=600 PRICE_YEARLY_EXTRA=250
   ```
   Se mudar os preços, mude também `Prices` em `lib/features/billing/billing_repository.dart` (é o que aparece na tela).
3. No Asaas, **Integrações > Webhooks** > novo webhook: URL `https://<id-do-projeto>.supabase.co/functions/v1/billing-webhook`, token de autenticação = o mesmo `ASAAS_WEBHOOK_TOKEN`, eventos de **cobranças** e de **assinaturas**.
4. Para ver o painel **Mais > Clínicas assinantes** (todos os gestores, quem paga, quem está bloqueado, liberar por cortesia ou até uma data), rode no SQL Editor com o seu e-mail de gestor:
   ```
   insert into platform_admins (user_id) select id from auth.users where email = 'seu-email@exemplo.com';
   ```
   E libere a sua própria conta por cortesia nesse painel.

Regras: assinatura vencida há mais de 5 dias bloqueia chefe e funcionários no banco (não só na tela); pacientes continuam vendo os dados deles. Cada clínica a mais do mesmo gestor soma ao valor, ajustado sozinho ao criar ou excluir empresa.

### 2. Primeiro acesso

1. Abra o site, aba **Gestor** > **Criar conta de gestor**.
2. Cadastre a empresa (Mais > Empresas e equipe), os funcionários e, se quiser, os dias de atendimento.
3. Na ficha de cada cliente, **Criar acesso ao app** gera o login dele.

### 3. Rodar e compilar

Informe a URL e a chave do Supabase (ou preencha os valores padrão em `lib/core/config.dart`):

```
flutter pub get
flutter run -d chrome --web-port 59474 --dart-define=SUPABASE_URL=https://fyzfzaaydxdcshxduopp.supabase.co --dart-define=SUPABASE_KEY=sb_publishable_SUA_CHAVE
flutter build web --release   --dart-define=...   (site: publique a pasta build/web)
flutter build appbundle       --dart-define=...   (Play Store)
flutter build ipa             --dart-define=...   (App Store, num Mac)
```

### 4. Lojas

- Identificador: `br.com.ortodoctor.app` (Android e iOS).
- Assinatura Android: crie a chave (`keytool -genkey -v -keystore ortodoctor.jks -keyalg RSA -keysize 2048 -validity 10000 -alias ortodoctor`) e o arquivo `android/key.properties` com `storePassword`, `keyPassword`, `keyAlias` e `storeFile`. Não envie esses arquivos para o git.
- Falta antes de publicar: ícone e tela de abertura próprios (hoje são os padrão do Flutter) e uma política de privacidade (exigida pelas lojas e pela LGPD).

## Testes

- `flutter analyze` e `flutter test` (regras de senha, CPF, dinheiro, horários da agenda, promoções e aprovação).
- `supabase/tests/run.sh`: aplica o esquema num Postgres local com um "Supabase mínimo" (`supabase_stub.sql`) e testa as regras de acesso dos três perfis (`test_rls.sql`), inclusive a pasta de arquivos (o paciente só vê os dele e não altera nada; outra empresa não vê).
- Em 21/10/2026 o app também foi testado de ponta a ponta com Auth (GoTrue) e PostgREST locais: cadastro de gestor, empresa, funcionário, cliente com acesso, agenda, parcelamento, recebimento, aprovação, relatórios, produtos, dúvidas e telas dos três perfis no navegador.

## Observações

- Senhas: o Supabase guarda com bcrypt (mais seguro que MD5/SHA-1 citados no documento original).
- Backup diário (RNF.8): o plano Pro do Supabase faz backup diário automático; no plano grátis, exporte pelo painel.
- Notificações push (RF.10 a RF.13): nesta versão os avisos aparecem na tela inicial do cliente (próxima consulta, pagamentos vencidos ou vencendo, promoções). Push no celular exige configurar Firebase (Android) e Apple Push (iOS).
- Este projeto não usa o banco do app antigo. Os dados antigos não são copiados automaticamente.
