# Compra atendida na 01 → nota de transferência → entrada na 03 (Fernanda Farah)

## Intenção
Quando um pedido de compra fica "Atendido" no Tiny da 01 (20.203.489/0001-06), gerar a nota de saída de transferência
para a 03 (20.203.489/0003-78) e dar entrada dela na 03 pelo XML, sem digitação. Separada da nota mensal, que continua.

## Abordagens
- **A. Pedido de compra "Atendido" (escolhida):** é o fluxo pedido. Exige aplicativo da API v3 autorizado na 01.
- **B. Nota de entrada registrada na 01:** usa os tokens atuais, mas pode pegar nota que não é mercadoria para revenda.

## Como funciona
1. Conexão v3 da 01 por OAuth, na aba Tiny do cadastro do cliente (várias contas por cliente, uma por CNPJ). Tokens criptografados. O refresh token dura 1 dia: o job renova e a
   tela avisa quando a conexão cair.
2. Job a cada 10 minutos lista os pedidos "Atendido" **com data a partir de 01/12/2026** (inclusive; decisão do usuário) e grava um registro por pedido (id único: nunca duas notas).
3. Antes da nota, confere: todo SKU existe na 01 e na 03, tem NCM, custo e quantidade. Faltou algo, para e mostra o motivo.
4. Cria a nota na 01 (CFOP 5152, pelo custo da compra) sem emitir. Fica "Aguardando aprovação".
5. "Aprovar e emitir" envia à SEFAZ. Com a nota autorizada, pega o XML.
6. Inclui o XML na 03 sem estoque e depois lança o estoque no depósito Fullfillment Log+ (a v2 aceita `id_deposito`), que vai
   virar o depósito padrão da 03.
7. Cada etapa guarda o id do Tiny. "Reexecutar" continua da etapa que falhou. Sem resposta do Tiny ao criar a nota, não
   tenta sozinho: pede para conferir se ela foi criada.

## Tela (Automações personalizadas)
Todas as compras atendidas a partir de 01/12/2026: número, data, fornecedor, valor, nota da 01, entrada na 03, situação, erro e os botões
Executar, Aprovar e emitir, Reexecutar e Ignorar. Chaves: execução automática e emitir sem aprovação. **As duas nascem desligadas** (decisão do usuário em 02/12/2026): o
job só lê as ordens atendidas e atualiza a lista, sem criar nota nem dar entrada. Cada ordem só roda quando alguém clica
em Executar na linha dela.
Ordens com data anterior a 01/12/2026 não aparecem nem são executadas, nem por clique. A tela da nota mensal avisa quais
transferências já saíram no período.

## Estoque Fullfillment Log+ → Shopify
Requisito do usuário: o que entrar no Fullfillment Log+ da 03 vai para a Shopify. Preferência: integração nativa do Tiny
na 03, só com esse depósito e só para o local Escritório (atende os pedidos online). Antes de ligar: em 02/12/2026 a
Shopify tinha 5.549 disponíveis no Escritório e 617 na Loja belvedere, e o balanço Shopify → Tiny soma os dois locais. Se
o total do Tiny for para o Escritório, o saldo da Belvedere é contado duas vezes. A rotina Shopify → Tiny fica desligada.

## Fora do escopo
"Lançar estoque ao emitir nota": configuração do painel do Tiny. Notas de devolução.

## Riscos a testar na primeira nota
Id do depósito na 03; casamento dos produtos do XML pelo SKU; se a 01 lança o estoque na compra e baixa na emissão.
CFOP, valor e impostos: confirmar com o contador antes da primeira emissão.
