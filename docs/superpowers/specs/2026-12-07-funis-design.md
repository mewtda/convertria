# Funis (Flows estilo Klaviyo) — design

Data: 2026-12-07

## Intenção

Hoje o CRM tem gatilhos soltos (recuperação de carrinho com 1 WhatsApp, pedido confirmado, boas-vindas de
campanha por segmento com data fixa), mas o cliente não consegue montar uma **sequência** própria. O pedido é
um construtor de funis igual ao do Klaviyo: o cliente escolhe um gatilho e monta, visualmente e sem ajuda,
passos como "espera 10 dias → e-mail A → espera 40 dias → e-mail B → WhatsApp", com bifurcações
("comprou? sim/não").

É uma **ferramenta nova, em paralelo**: não substitui nem migra a recuperação de carrinho, o pedido confirmado
ou as boas-vindas das campanhas. Esses continuam como estão.

## Objetivos

- Tela visual de funil (árvore vertical auto-organizada, como o Klaviyo) onde o lojista cria, edita, liga e
  desliga funis sozinho.
- Gatilhos: **abandonou checkout** e **entrou num segmento/lista**.
- Passos: **Esperar**, **Enviar e-mail**, **Enviar WhatsApp**, **Divisão condicional** (sim/não) e
  **Divisão pelo gatilho** (sim/não, só no gatilho de checkout).
- **Filtros do funil** (Klaviyo "flow filters"): quem deixa de atender sai antes do próximo envio. Padrão do
  checkout: "não comprou desde que entrou no funil".
- Números por passo no próprio desenho (enviados, aberturas, cliques, vendas atribuídas) e uma lista de quem
  está/passou pelo funil.
- Modelos prontos para começar rápido (ex.: "Carrinho abandonado — 3 lembretes").
- Modo teste (e-mail/telefone de teste), como nas automações atuais.

## Não-objetivos (v1)

- Divisão A/B, SMS, webhook, "atualizar perfil", gatilhos por evento além dos dois acima (pós-compra,
  aniversário, navegou no produto…). O modelo de dados deve permitir acrescentar depois.
- "Smart sending" entre fontes (não mandar se recebeu campanha nas últimas X horas).
- Arrastar caixas livremente pela tela: a posição é sempre calculada pelo layout.
- Migrar/unificar as automações existentes.

## Anti-objetivos (seria fracasso mesmo funcionando)

- Disparar em massa ao ligar: carrinhos antigos ou quem já estava no segmento recebendo mensagens de uma vez.
- Mandar "volte e finalize sua compra" para quem já comprou.
- Mandar a mesma mensagem duas vezes para a mesma pessoa (reprocessamento, job duplicado).
- Mandar e-mail para quem está na lista de recusa, ou WhatsApp de madrugada.
- Editor confuso a ponto de o lojista precisar de nós.

## Abordagens consideradas

1. **React Flow (`@xyflow/react`) + dagre** — escolhida. Biblioteca mais usada para esse tipo de editor, MIT,
   mantida; zoom/pan/minimapa prontos; dagre em direção `TB` dá a árvore vertical. Traz React, mas só nesta
   página (esbuild já compila JSX).
2. Drawflow / Flowy (JS puro) — encaixam no stack atual, mas o Drawflow parece parado (0.0.60, um
   mantenedor) e ambos são de tela livre; o layout em árvore ficaria por nossa conta.
3. Árvore própria em HTML/CSS + Stimulus — zero dependência, mas zoom/pan e árvores largas ficam menos polidos.

Usuário escolheu a 1.

## Como funciona hoje (o que reaproveitar)

- Envio de e-mail: `Campaigns::Senders::Email` → `Ses::SendEmailService` + `EmailTemplates::Message`
  (variáveis `{nome}`, `{loja}`), `EmailSuppression`, `Billing::Usage`.
- Envio de WhatsApp: `Whatsapp::Cloud::Api#send_template`, `WhatsappChats::LogOutbound`; o tratamento de
  erros (`RateLimited`, `Paused`, `Blocked`…) em `Campaigns::Senders::Whatsapp` e
  `SendCartRecoveryTemplateJob` (inclui botão de link com o slug do checkout → `/carrinho/:slug` e botão
  "Copiar código" com cupom).
- Condições: `Segments::Rules` (campos de perfil, compras, produto, tag, RFM, marketing, segmento) sobre
  `CustomerProfile`.
- Checkouts: `AbandonedCheckout` (sincronizado a cada 10 min; `completed_at` = recuperado). Só Shopify hoje.
- Eventos de e-mail: `email_events` (aberturas/cliques via SES, ligados por `ses_message_id` e
  `campaign_recipient_id`/`order_confirmation_delivery_id`).
- Atribuição de vendas: `Campaigns::Performance` (janela de 7 dias após o envio).
- Agendamentos: `config/schedule.yml` (sidekiq-cron).

## Design

### Modelo de dados

- **`flows`**: `client_id`, `name`, `status` (`draft` | `live` | `paused`), `trigger_type`
  (`checkout_abandoned` | `segment_entered`), `trigger_config` jsonb (`segment_id`; para checkout,
  `wait_minutes` antes de considerar abandonado, padrão 60), `filters` jsonb (regras no formato do
  `Segments::Rules` + flag `exit_on_purchase`), `definition` jsonb (a árvore de passos, abaixo),
  `test_email`, `test_phone`, `activated_at`, timestamps.
- **`flow_runs`** (uma pessoa passando pelo funil): `flow_id`, `client_id`, `customer_profile_id` (nullable),
  `customer_id` (nullable), `abandoned_checkout_id` (nullable), `email`, `phone`, `name`, `current_step_id`,
  `next_run_at`, `status` (`active` | `completed` | `exited` | `failed`), `exit_reason`, `entered_at`,
  `finished_at`, `path` jsonb (passos por onde passou, para depuração e números). Índice único parcial:
  uma run `active` por (`flow_id`, `customer_profile_id`) e por (`flow_id`, `abandoned_checkout_id`).
- **`flow_deliveries`** (cada envio): `flow_run_id`, `flow_id`, `step_id`, `channel`, `status`
  (`sent` | `failed` | `blocked` | `skipped`), `email`, `phone`, `provider_message_id`, `error`,
  `sent_at`. Índice único (`flow_run_id`, `step_id`) = nunca manda o mesmo passo duas vezes.
- **`flow_segment_members`** (só gatilho de segmento): `flow_id`, `customer_profile_id`, `seen_at`. É a foto
  de quem já estava no segmento, para detectar quem **entrou**.
- `email_events`: nova coluna `flow_delivery_id`; o webhook do SES liga pelo tag `source: 'flow'`.

### Definição do funil (`definition`)

Árvore com ids estáveis (o React Flow/dagre só desenha; a fonte é esta estrutura):

```json
{ "start": "s1",
  "steps": {
    "s1": { "type": "delay", "amount": 10, "unit": "days", "next": "s2" },
    "s2": { "type": "email", "email_template_id": 12, "next": "s3" },
    "s3": { "type": "split", "rules": { ...Segments::Rules + condições do funil... },
            "yes": "s4", "no": "s5" },
    "s4": { "type": "whatsapp", "whatsapp_template_id": 7, "coupon_code": null, "next": null },
    "s5": { "type": "delay", "amount": 40, "unit": "days", "next": null } } }
```

Tipos: `delay` (minutos/horas/dias), `email`, `whatsapp`, `split` (condicional), `trigger_split`
(valor do carrinho ≥ X, carrinho contém produto). Sem ciclos; todo `next`/`yes`/`no` aponta para passo
existente ou `null` (fim).

Condições extras do `split`, além das do segmento: "abriu algum e-mail deste funil", "clicou em algum e-mail
deste funil", "comprou desde que entrou", "recuperou o carrinho" (checkout).

### Validação ao ligar

Ligar (`live`) exige: gatilho completo; ao menos um envio; todo `email` com template da loja; todo
`whatsapp` com modelo aprovado (e cupom quando o modelo tem "Copiar código"); domínio SES verificado se houver
e-mail; API Oficial configurada se houver WhatsApp. Rascunho salva incompleto. Mensagens de erro em PT-BR
apontando o passo (o editor destaca a caixa).

### Entrada (gatilhos)

- **Checkout abandonado** — job a cada 5 min: checkouts da loja com `completed_at` nulo,
  `checkout_created_at` ≥ `activated_at` e criados há ≥ `wait_minutes`, sem run ativa para o mesmo
  checkout nem para a mesma pessoa (por e-mail/telefone/perfil) neste funil. Precisa de e-mail ou telefone.
  Liga ao `CustomerProfile` quando achar.
- **Entrou no segmento** — job a cada 15 min por funil ativo: calcula o segmento (`Segment#profiles`), quem
  não está em `flow_segment_members` entra no funil e é gravado lá. Ao **ligar**, grava a foto atual sem
  inscrever ninguém (opção na tela "incluir também quem já está no segmento", desmarcada por padrão, com
  contagem e aviso de custo). Quem sai e volta ao segmento não entra de novo (fica na foto) — v1.
- Uma pessoa pode estar em funis diferentes ao mesmo tempo; no mesmo funil, uma run ativa por vez.

### Motor

- `Flows::TickJob` a cada minuto (schedule.yml) pega runs `active` com `next_run_at <= agora` e enfileira
  `Flows::AdvanceJob(run_id)`.
- `AdvanceJob` trava a run (`with_lock`) e anda pela árvore até parar:
  1. Antes de cada envio, checa os **filtros do funil** e a saída por compra; não atende → `exited` com motivo.
  2. `delay` → grava `next_run_at` e para.
  3. `split`/`trigger_split` → avalia, segue `yes`/`no`.
  4. `email`/`whatsapp` → cria `flow_delivery` (o índice único impede duplicar) e envia; segue para o
     próximo passo na mesma execução.
  5. `next: null` → `completed`.
- Falhas temporárias (SES throttle, Meta fora, limite do plano, modelo pausado) **não** avançam: reagendam
  a run (1 min a 1 h, como as campanhas). Recusa da pessoa (supressão, bloqueio, número inválido) marca a
  entrega `blocked`/`failed` e o funil **segue** para o próximo passo.
- **Horário de WhatsApp**: envio de WhatsApp que cair entre 21h e 8h (America/Sao_Paulo) espera até 8h.
  E-mail sai a qualquer hora.
- **Funil pausado**: runs congelam (o tick ignora); ao retomar, envios atrasados saem. **Funil editado com
  gente dentro**: alterações valem para os próximos passos; se o passo atual de uma run foi apagado, ela
  segue para o `next` que o passo apagado tinha (o editor guarda esse remapeamento ao apagar); se não der,
  `exited` com "passo removido".
- **Modo teste**: com e-mail/telefone de teste, só entra quem bate com eles (como as automações atuais).

### Envio

- Extrair dos senders de campanha um núcleo reutilizável (mandar e-mail/WhatsApp para um endereço com um
  template, devolvendo o resultado) em vez de duplicar; campanhas passam a usá-lo sem mudar comportamento.
- E-mail: `EmailTemplates::Message` com `{nome}`, `{loja}` e, no gatilho de checkout, `{link_carrinho}`
  (link `/carrinho/:slug`); o botão padrão do template aponta para o carrinho nesse gatilho.
  Respeita `EmailSuppression` e o link de descadastro. Consentimento (decidido pelo usuário): recebe todo
  mundo com e-mail que não está na lista de recusa, sem exigir aceite de marketing; vale para os dois
  gatilhos (mesma regra de envio das campanhas, `Campaigns::Audience`).
- WhatsApp: mesma montagem do `SendCartRecoveryTemplateJob` (nome em `{{1}}`, slug do checkout no botão de
  link, cupom no "Copiar código"); registra no chat via `LogOutbound` com label "Funil: <nome>".
- Contabiliza no `Billing::Usage` como os demais envios.

### Telas

- **Lista** (`/crm/funis`): nome, gatilho, status (rascunho/ativo/pausado), pessoas ativas, enviados,
  vendas atribuídas (7 dias, mesma regra das campanhas). Botões: novo funil (em branco ou modelo pronto),
  duplicar, pausar/ligar, excluir. Entrada no menu ao lado de Automações/Campanhas.
- **Editor** (`/crm/funis/:id/editar`): ilha React (`app/javascript/flows.jsx`, montada num `div` da página
  Rails) com React Flow + dagre `TB`:
  - Caixa do gatilho no topo; caixas por passo com ícone, resumo ("Esperar 10 dias", nome do template) e
    números (enviados / aberturas / cliques / vendas).
  - "+" em cada ligação abre o menu de passos para inserir ali; split abre dois ramos "Sim"/"Não" lado a lado.
  - Clicar numa caixa abre painel lateral (offcanvas Bootstrap) para editar: escolha de template com
    pré-visualização, regras do split reaproveitando o construtor de condições dos segmentos.
  - Zoom, arrastar a tela, minimapa; sem arrastar caixas.
  - Salvar = PATCH JSON da `definition`; o servidor valida e devolve erros por passo. Aviso de alterações
    não salvas (`leave_guard`).
- **Pessoas no funil**: lista das runs (nome, entrou em, passo atual, status/motivo de saída, envios).
- Visual no padrão do painel (Bootstrap, mesmas cores/ícones); tudo em PT-BR.

### Modelos prontos

- "Carrinho abandonado": gatilho checkout (1 h) → WhatsApp → 1 dia → e-mail → 2 dias → split "abriu
  e-mail?" → e-mail com cupom / WhatsApp. Saída por compra ligada.
- "Boas-vindas do segmento": entrou no segmento → e-mail → 3 dias → e-mail.
- "Reativação": entrou no segmento (ex. inativos 60 dias) → e-mail → 10 dias → e-mail → 30 dias → WhatsApp.
Criados como rascunho; o lojista escolhe os templates antes de ligar.

## Restrições

- Rails + esbuild + Stimulus/Bootstrap; o script `build` só pega `app/javascript/*.js` — precisa incluir
  `.jsx` (ou loader jsx). Dependências novas: `react`, `react-dom`, `@xyflow/react`, `@dagrejs/dagre`.
- `.env` de desenvolvimento aponta para o banco remoto: **não rodar migrações em dev**; testes locais com
  `PARALLEL_WORKERS=1`.
- Checkout abandonado existe só para lojas Shopify hoje; para Nuvemshop o gatilho aparece desabilitado.

## Depois da v1: checkout abandonado na Nuvemshop

Fase separada. O funil não muda; só a origem dos checkouts.

- API: `GET /checkouts` (paginado, `since_id`), payload com `contact_email`, `contact_phone`,
  `contact_name`, `products`, `total`, `abandoned_checkout_url`, `completed_at`. `POST
  /checkouts/{id}/coupon` aplica cupom (`write_orders`). Leitura exige `read_orders`.
- Não há webhook de carrinho: polling a cada 10 min (como a Shopify). O carrinho pode surgir até 6 h após o
  abandono e só a partir da 2ª etapa do checkout; a API só devolve os últimos 30 dias.
- Plano: sync grava em `abandoned_checkouts` com prefixo `nuvemshop-` e o `abandoned_checkout_url`;
  recuperado por `completed_at` ou pelo pedido pago que já chega por webhook; `/carrinho/:slug` redireciona
  para o link da Nuvemshop; liberar o gatilho no editor para lojas Nuvemshop.

## Decisões minhas (o usuário pode corrigir)

- Árvore em jsonb no `flows` (não tabela de passos) — o editor salva tudo de uma vez e a validação é única.
- Janela de WhatsApp 8h–21h; e-mail a qualquer hora.
- Gatilho de segmento verificado a cada 15 min; quem sai e volta não reentra (v1).
- Ao ligar, ninguém do passado entra (checkbox opcional para o segmento).
- Atribuição de venda: 7 dias após um envio do funil, como as campanhas.
- Edição de funil ativo permitida, com o remapeamento descrito acima.
- Reentrada: no mesmo funil, a pessoa só volta a entrar depois que a run anterior terminou.
- Se a recuperação de carrinho antiga e um funil de checkout estiverem ligados juntos, a pessoa pode receber
  as duas: o editor e a lista mostram um aviso, mas não bloqueiam.

## Como ficou na implementação (desvios do texto acima)

- Layout: em vez do dagre, um layout de árvore próprio (o dagre trocava os lados do Sim/Não); o React Flow só desenha.
- Divisão condicional: condições prontas ("comprou desde que entrou", "abriu/clicou em e-mail do funil", "está no
  segmento X", e no checkout "valor do carrinho ≥", "carrinho tem o produto"). "Está no segmento" cobre qualquer
  regra de segmento, sem embutir o construtor de regras no editor.
- Filtros do funil: só "sair ao comprar" (padrão ligado). Filtros por regras ficam para depois.
- Passo apagado: o editor grava `definition.removed[id] = passo que ficou no lugar`; quem estava parado nele segue
  dali. No ramo "Não" apagado junto com a divisão, a pessoa conclui o funil.
- O gatilho não muda depois que o funil foi ligado (duplique para trocar).
- Checkout entra só até 24 h além da espera configurada (carrinho velho não entra, nem ao religar).
- Uma passagem ativa por pessoa e funil, identificada por cadastro, e-mail ou telefone.
- Vendas atribuídas só por pessoas com cadastro (CustomerProfile), crédito ao último envio antes do pedido.
- Envio do funil tem senders próprios (mesmo padrão das campanhas), sem refatorar as campanhas.

## Fica para quem implementar

- Detalhes do layout das caixas, ícones e textos, dentro do padrão do painel.
- Como extrair o núcleo de envio das campanhas sem mudar o comportamento delas (com testes antes).
- Estrutura de jobs/services e testes.
