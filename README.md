<p align="center">
  <img src="app/assets/images/og/convertria.jpg" width="100%" alt="Convertria: CRM by Mewtda">
</p>

<h1 align="center">Convertria: CRM by Mewtda</h1>

<p align="center">
  <img src="https://img.shields.io/badge/Ruby-3.2.2-CC342D?logo=ruby&logoColor=white" alt="Ruby">
  <img src="https://img.shields.io/badge/Rails-7.2-CC0000?logo=ruby-on-rails&logoColor=white" alt="Rails">
  <img src="https://img.shields.io/badge/PostgreSQL-4169E1?logo=postgresql&logoColor=white" alt="PostgreSQL">
  <img src="https://img.shields.io/badge/Sidekiq-Redis-DC382D?logo=redis&logoColor=white" alt="Sidekiq">
  <img src="https://img.shields.io/badge/Shopify-Admin%20API-7AB55C?logo=shopify&logoColor=white" alt="Shopify">
</p>

## Sobre o projeto

O **Convertria** é o CRM omnichannel da Mewtda para lojas Shopify: vendas, clientes e mensagens por
WhatsApp, e-mail e SMS num painel só. Cada loja (cliente) tem o seu espaço, com os módulos que contratou.

- **Trackeamento do site**: visitas, funil de conversão e vendas em tempo real.
- **Vendas**: dashboard de faturamento, pedidos, ticket médio e custo de anúncios (Google Ads).
- **Loja**: pedidos, clientes e produtos sincronizados com a Shopify, favoritos e "De volta ao estoque".
- **Mensagens**: chat e campanhas de WhatsApp (Evolution API / Z-API), e-mail marketing com editor de
  blocos (Amazon SES), segmentos e listas.
- **Automações**: fluxos visuais, recuperação de carrinho, confirmação de pedido e automações
  personalizadas por loja (ex.: integração com o Tiny).
- **Widgets na loja**: popups, tabela de medidas, "Descubra seu tamanho" e provador virtual.
- **App na Shopify**: cada cliente tem o seu app embutido no admin da Shopify, com os módulos ligados.
- **Site institucional** da Mewtda (lojas Shopify, app e CRM) no mesmo projeto.

## Endereços

| | Endereço |
| --- | --- |
| Site | https://convertria.com.br |
| Painel (CRM) | https://app.convertria.com.br |

Em `app.convertria.com.br` a raiz vai direto para o login do painel; nos outros hosts abre o site.
O painel fica em `/crm`.

## Tecnologias

Rails 7.2 (monolito) com Hotwire (Turbo e Stimulus), React em alguns módulos (esbuild), Bootstrap 5 e Sass,
PostgreSQL, Sidekiq + Redis para filas e tarefas agendadas, Devise para login e a gem `shopify_api`.

## Instalação

### Requisitos

- Ruby 3.2.2
- Node.js e npm
- PostgreSQL
- Redis (para o Sidekiq)

### Passo a passo

```bash
git clone https://github.com/mewtda/convertria.git
cd convertria

bundle install
npm install

# crie o .env (veja a tabela abaixo)
bin/rails db:prepare

npm run build && npm run build:css
bin/rails server               # http://localhost:3000
bundle exec sidekiq -C config/sidekiq.yml   # em outro terminal
```

### Com Docker

```bash
docker-compose up --build -d   # http://localhost:3000
```

### Variáveis de ambiente (`.env`)

| Variável | Para quê |
| --- | --- |
| `DATABASE_URL` | Banco PostgreSQL |
| `AR_ENCRYPTION_PRIMARY_KEY`, `AR_ENCRYPTION_DETERMINISTIC_KEY`, `AR_ENCRYPTION_KEY_DERIVATION_SALT` | Criptografia dos dados sensíveis (tokens das lojas) |
| `SHOPIFY_API_KEY`, `SHOPIFY_API_SECRET` | App da Shopify |
| `AWS_SES_ACCESS_KEY_ID`, `AWS_SES_SECRET_ACCESS_KEY`, `AWS_SES_REGION` | Envio de e-mails (Amazon SES) |
| `TWO_STEP_LOGIN_ENABLED` | `true` liga o código por e-mail no login (desligado por padrão) |
| `ACCOUNT_MAIL_FROM` | Remetente dos e-mails de acesso (padrão: `Convertria <naoresponda@convertria.com.br>`) |
| `APP_HOST` | Host dos links nos e-mails (padrão: `app.convertria.com.br`) |
| `EVOLUTION_API_URL`, `EVOLUTION_API_KEY` | WhatsApp pela Evolution API |
| `ZAPI_INSTANCE_ID`, `ZAPI_INSTANCE_TOKEN`, `ZAPI_CLIENT_TOKEN` | WhatsApp pela Z-API |
| `GOOGLE_ADS_*` | Custos de anúncios do Google Ads |
| `FASHN_API_KEY` | Provador virtual |

## Deploy (Heroku)

O `Procfile` roda as migrações na fase `release` e sobe os processos `web` (Rails) e `worker` (Sidekiq).

## Licença

Veja [LICENSE](LICENSE).
