# Pré-venda da Fernanda Farah — tela no admin da Shopify

Data: 2026-12-08

## Por quê

A Fernanda Farah quer vender peças antes de elas existirem (produção sob encomenda), com
quantidade limitada, deixando claro para a cliente que é pré-venda e quando chega. Depois,
o Daniel vai montar uma notificação separada avisando essas clientes sobre o item — então
cada item de pré-venda precisa ficar marcado no pedido e guardado no Convertria.

A loja tem um app Shopify próprio (Client ID/secret em Integrações → Shopify, conectado por
OAuth em `ShopifyAuthController`), hoje usado só como fonte do token. A ideia é dar a esse app
uma tela dentro do admin da Shopify, igual ao Pode Trocar (`pode-trocar-shopify-app`,
`Shopify::EmbeddedController` + `embedded = true` + `application_url`).

## Objetivos

1. **Tela embutida no admin** (app da Fernanda): escolher um produto e, por variante,
   definir **quantidade de pré-venda** e **data de chegada**. Salvar.
2. Ao salvar, a quantidade **é somada ao estoque normal da variante** (ajuste de inventário
   na Shopify) e a variante fica com **"continuar vendendo sem estoque" desligado** —
   nunca vende além do que tem.
3. **Na página do produto**, fixo **acima do botão "Adicionar ao carrinho"**:
   *"Pré-venda · produção em X dias"*, X = dias até a data de chegada, decrescendo a cada dia.
   Troca ao mudar de variante; não aparece em variantes sem pré-venda ativa.
4. **No pedido**: o item em pré-venda entra no carrinho com uma propriedade de item visível
   (ex.: `Pré-venda: chega em 20/01/2027`), que aparece no carrinho, checkout e pedido.
   O pedido recebe a tag `pré-venda`.
5. **No Convertria**: fica registrado cada item de pré-venda vendido (pedido, cliente,
   variante, quantidade, data prevista), base da notificação futura.

## Fim da pré-venda (decidido)

- **Esgotaram as unidades de pré-venda** (contadas pelos pedidos): mensagem e propriedade
  somem sozinhas.
- **A data chegou**: a contagem vai até "chega hoje"; depois disso, some sozinha.
- **Variante já tinha estoque real**: enquanto a pré-venda está ativa, a variante inteira é
  tratada como pré-venda (toda compra leva a mensagem/propriedade).
- **Nunca vende sem estoque** (`inventoryPolicy: DENY` nas variantes em pré-venda).

## Não-objetivos

- A notificação às clientes (feita depois, à parte, em cima do registro do item 5).
- Cobrança diferida / selling plans nativos de pré-venda da Shopify — a venda é normal.
- Generalizar para outras lojas agora. (O desenho por cliente não deve impedir isso depois:
  o secret usado para validar a sessão é o do cliente, não uma chave global.)
- Assinatura/planos como no Pode Trocar.

## Anti-objetivos

- Vender mais que o estoque.
- Item de pré-venda chegar no pedido sem marcação (a notificação depende disso).
- Mexer no estoque de variantes que não foram configuradas.

## Abordagem

Uma única abordagem faz sentido; as alternativas descartadas:

- **Bloco de app (theme app extension) para a mensagem** — descartado: a propriedade do item
  precisa entrar no formulário do produto e a mensagem precisa ficar fixa acima do botão;
  um bloco teria que adivinhar o DOM do tema. Como o tema é nosso (`fernandafarah-theme`),
  o snippet vai direto no tema.
- **Selling plans de pré-venda da Shopify** — descartado: exige cobrança/fluxo próprios e não
  é o que foi pedido (venda normal em cima de estoque).

**Escolhida:**

1. **Tela embutida no Convertria.** Rota nova (ex.: `/shopify/app`) configurada como
   `application_url` do app da Fernanda, `embedded = true`. Autenticação pelo session token
   (JWT HS256) da App Bridge, validado com o `shopify_api_secret` **do cliente** cujo
   `shopify_api_key` bate com o `aud` do token e cujo `shopify_shop_url` bate com `dest`.
   Chamadas à Admin API usam o `shopify_access_token` já salvo do cliente.
   `config/shopify.rb` usa chave global — não serve aqui; validar o JWT manualmente
   (como `Shopify::SessionTokenService` do Pode Trocar faz, adaptado por cliente).
   Cabeçalho `Content-Security-Policy: frame-ancestors https://<loja> https://admin.shopify.com`.
2. **Dados na variante** (metafields, namespace do app, ex. `convertria.pre_venda`): JSON com
   `quantidade`, `data_chegada`, `ativa`. Lidos pelo tema via Liquid. Também guardados no
   Convertria (tabela de configurações de pré-venda por variante) para a contagem.
3. **Estoque:** ao salvar, `inventoryAdjustQuantities` (+quantidade) no local escolhido na
   tela (padrão: local principal) e `inventoryPolicy: DENY` na variante. Editar a quantidade
   depois ajusta pela diferença.
4. **Tema** (`fernandafarah-theme`, `sections/main-product.liquid`, perto de
   `.product-form__buttons`): snippet `pre-venda` que renderiza a mensagem e um
   `<input type="hidden" name="properties[Pré-venda]">` dentro do `form 'product'`.
   JS troca/remove ambos ao mudar de variante; conta dias pela data de chegada no navegador
   (para não depender de cache de página). Some se `ativa` falso, data passada ou variante
   sem estoque.
5. **Pedidos:** webhook `orders/create` registrado na loja pelo app (HMAC validado com o
   secret do cliente) → para cada item com a propriedade `Pré-venda`, grava o registro
   (item 5 dos objetivos), adiciona a tag `pré-venda` ao pedido e soma ao vendido da
   variante. Ao atingir a quantidade, marca `ativa: false` no metafield.
   Rede de segurança: rotina diária que relê pedidos recentes e corrige faltas.
6. **Escopos:** o OAuth hoje pede `read_orders,write_orders,read_products,read_checkouts,write_customers`.
   Precisa somar `write_products` (metafields/policy), `write_inventory`, `read_locations`.
   Como `SCOPE` é uma constante usada por todos os clientes, a mudança afeta todos os apps
   próprios no próximo reconectar — avaliar deixar os escopos extras só para quem usa
   pré-venda. A Fernanda precisa reaprovar o app uma vez.

## Restrições

- Dev aponta para o banco remoto: migração só pelo fluxo normal de deploy, nunca `db:migrate` em dev.
- Testes com `PARALLEL_WORKERS=1`.
- Sem commits automáticos; o Daniel revisa e commita.
- O tema é outro repositório e precisa ser publicado à parte.

## Fica para quem implementar

- Nome exato das rotas, tabelas e do namespace do metafield.
- Layout da tela (Polaris web components / App Bridge como no Pode Trocar), busca de produto
  (resource picker da App Bridge é o caminho natural).
- Pedido cancelado devolve a unidade à contagem de pré-venda? Sugestão: sim, via
  `orders/cancelled`; se ficar complexo, só na rotina diária.
- Texto exato: "produção em X dias", "produção em 1 dia", "chega hoje".
- Como apontar a `application_url` do app da Fernanda (Partner Dashboard ou um
  `shopify.app.toml` próprio, só para config).
