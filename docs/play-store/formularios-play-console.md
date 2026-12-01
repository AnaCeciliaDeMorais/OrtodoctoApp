# Multi Enterprises na Google Play: respostas prontas para a Play Console

Copie e cole estas respostas ao preencher a Play Console. Onde estiver [entre colchetes], troque pelo dado real.

## 1. Página da loja (Presença na loja > Página principal da loja)

- **Nome do app:** Multi Enterprises
- **Descrição curta (até 80 caracteres):** Agenda, caixa, clientes e cobranças da sua empresa em um só app.
- **Ícone (512×512):** `docs/play-store/icone-loja-512.png`
- **Gráfico de destaque (1024×500):** `docs/play-store/faixa-destaque-1024x500.png`
- **Capturas de tela do celular:** no mínimo 2 (recomendado 4 a 8), tiradas do app no celular. Sugestão: login, agenda do dia, ficha do cliente, caixa, tela inicial do cliente.
- **Categoria:** Empresas (ou Medicina)
- **E-mail de contato:** [E-MAIL DE CONTATO]
- **Site:** [ENDEREÇO DO SITE]

**Descrição completa:**

> O Multi Enterprises organiza o dia a dia da sua empresa no celular e no computador.
>
> PARA A CLÍNICA
> • Agenda por dia, com etiquetas (atendimento, avaliação, retorno e outras, que a empresa define) e limite de clientes por horário.
> • Ficha do cliente com dados, histórico de atendimentos, cobranças e pasta de documentos (boletos, PDFs e imagens).
> • Cobranças e parcelas, recebimento com várias formas de pagamento e aprovação do gestor.
> • Caixa por funcionário, relatório mensal de vendas em Excel ou PDF e dashboard de lucros e atendimentos.
> • Produtos e promoções com foto, que os clientes veem no app.
> • Várias empresas na mesma conta do gestor, cada uma com a sua equipe.
>
> PARA O CLIENTE
> • Próximos atendimentos e lembretes de retorno.
> • Cobranças em aberto e boletos para baixar.
> • Promoções da empresa.
> • Conversa com a empresa para tirar dúvidas.
>
> O acesso do cliente é criado pela empresa. Os dados de cada empresa ficam separados e protegidos.

## 2. Conteúdo do app (Política > Conteúdo do app)

### Política de privacidade
`[ENDEREÇO DO SITE]/privacidade.html`

### Acesso ao app
Marque **"Todas ou algumas funcionalidades estão restritas"** e adicione as instruções:

- **Gestor:** e-mail `[E-MAIL DA CONTA DE REVISÃO]`, senha `[SENHA]`. Na tela de login, toque na aba **Gestor** e entre.
- **Cliente:** e-mail `[E-MAIL DO CLIENTE DEMO]`, senha `[SENHA]`. Na tela de login, use a aba **Empresa**.
- Observação: "Contas de demonstração com dados fictícios. Não há verificação em duas etapas."

A empresa de demonstração é criada pelo arquivo `supabase/extras/conta_revisao_google.sql` (o passo a passo está no começo dele).

### Anúncios
**Não**, o app não contém anúncios.

### Classificação do conteúdo
- Categoria: **Utilitário, produtividade, comunicação ou outro**.
- Violência, sexo, linguagem, drogas, jogos de azar: **Não** para tudo.
- Os usuários podem interagir ou trocar informações? **Sim** (o cliente conversa com a empresa pela tela de Dúvidas).
- Compartilha a localização? **Não**. Permite compras de produtos digitais? **Não**.
- Resultado esperado: **Livre / Todos**.

### Público-alvo
- Faixa etária: **18 anos ou mais**.
- O app não é direcionado a crianças.

### Apps de saúde
O app trata dados de atendimento de clientes. Marque a opção sobre **gestão de serviços de saúde / agendamento e cadastro de clientes** (a mais próxima de "gerenciamento de clínica ou empresa"). Ele **não** é um dispositivo médico e não faz diagnóstico.

### Recursos financeiros
Marque **"Meu app não oferece recursos financeiros"**. A empresa só registra cobranças dos próprios clientes; o app não empresta, não investe e não processa pagamento.

### App governamental
**Não**.

## 3. Segurança dos dados (Data safety)

**Visão geral**
- O app coleta ou compartilha algum dos tipos de dados exigidos? **Sim**
- Todos os dados coletados são criptografados em trânsito? **Sim** (HTTPS)
- Você oferece um meio para os usuários solicitarem a exclusão dos dados? **Sim**
- **URL para excluir a conta:** `[ENDEREÇO DO SITE]/excluir-conta.html`

**Compartilhamento:** marque **"Não compartilhamos dados com terceiros"**. O Supabase (onde o banco fica) é prestador de serviço e, pela regra do Google, não conta como compartilhamento.

**Tipos de dados coletados.** Para todos abaixo: **Coletado: Sim**, **Compartilhado: Não**, **Processado de forma temporária: Não**, **Finalidade: Funcionalidade do app** (e também **Gerenciamento da conta** onde indicado).

| Categoria na Play Console | Tipo | Obrigatório ou opcional | Finalidade |
|---|---|---|---|
| Informações pessoais | Nome | Obrigatório | Funcionalidade do app, Gerenciamento da conta |
| Informações pessoais | Endereço de e-mail | Obrigatório | Funcionalidade do app, Gerenciamento da conta |
| Informações pessoais | Número de telefone | Opcional | Funcionalidade do app |
| Informações pessoais | Endereço | Opcional | Funcionalidade do app |
| Informações pessoais | Outras informações (CPF, data de nascimento, responsável) | Opcional | Funcionalidade do app |
| Informações financeiras | Histórico de compras (cobranças e pagamentos) | Obrigatório | Funcionalidade do app |
| Saúde e condicionamento físico | Informações de saúde (atendimentos e observações da equipe) | Obrigatório | Funcionalidade do app |
| Mensagens | Outras mensagens no app (dúvidas) | Opcional | Funcionalidade do app |
| Fotos e vídeos | Fotos (produtos e promoções) | Opcional | Funcionalidade do app |
| Arquivos e documentos | Arquivos e documentos (boletos e documentos da pasta do cliente) | Opcional | Funcionalidade do app |

**Não coletamos:** localização, contatos do celular, identificadores do aparelho, dados de uso para análise, registros de falhas, publicidade.

## 4. Versão e testes

- Gere o arquivo com `gerar-android.bat` (precisa do `android\key.properties`).
- **Conta pessoal criada depois de nov/2023:** antes da produção, rode um **teste fechado com pelo menos 12 testadores por 14 dias seguidos**. Cadastre os e-mails (Gmail) dos testadores na faixa "Teste fechado" e peça que instalem pelo link de participação e mantenham o app instalado.
- **Conta de organização (CNPJ):** pode ir direto para produção depois da revisão.
