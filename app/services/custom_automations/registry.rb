module CustomAutomations
  # Automações feitas sob medida pra um cliente. Cada entrada diz pra quais
  # clientes ela aparece — o match é pelo nome normalizado (sem acento, espaço
  # ou hífen), então "Fernanda Farah", "fernanda-farah" e "FernandaFarah" batem.
  module Registry
    AUTOMATIONS = {
      'fernanda_farah_transfer_note' => {
        title: 'Nota de transferência mensal (matriz → e-commerce)',
        tab_label: 'Nota de transferência',
        description: 'Lê os pedidos do período na Shopify, monta uma NF de transferência (CFOP 5152) no Tiny da ' \
                     'matriz em nome da filial do e-commerce, gera a planilha de conferência e só emite depois ' \
                     'da aprovação.',
        icon: 'fa-solid fa-file-invoice',
        client_keys: %w[fernandafarah]
      }
    }.freeze

    # Rotinas sob medida que rodam sozinhas: cada uma é um service com
    # `new(client, **options).call`, ligada aos clientes de client_keys, e
    # aparece na tela de Automações personalizadas desses clientes. O
    # CustomAutomations::RoutineJob (Heroku Scheduler, a cada 10 min) roda
    # todas — pra criar outra, basta o service e uma entrada aqui.
    ROUTINES = {
      'oneway_address_number_fix' => {
        title: 'Correção de endereço de entrega',
        tab_label: 'Correção de endereço',
        description: 'Nos pedidos ainda não enviados: leva o número da casa do complemento para a rua, ' \
                     'remove número e complemento repetidos e corrige acento maiúsculo ("SÃo Paulo").',
        icon: 'fa-solid fa-location-dot',
        frequency: 'A cada 10 minutos',
        service: 'CustomAutomations::OnewayAddressNumberFix',
        options: { lookback_hours: 72 },
        client_keys: %w[oneway]
      },
      'weekly_sales_report' => {
        title: 'Resumo semanal por e-mail',
        tab_label: 'Resumo semanal',
        description: 'Toda segunda às 8h manda por e-mail o que a loja vendeu na semana anterior (faturamento, ' \
                     'pedidos, produtos mais vendidos) e as variantes com estoque baixo no site.',
        icon: 'fa-solid fa-envelope-open-text',
        frequency: 'Toda segunda às 8h',
        service: 'CustomAutomations::WeeklySalesReport',
        configurable: true,
        client_keys: %w[fernandafarah]
      },
      'tiny_stock_sync' => {
        title: 'Estoque da Shopify → Tiny',
        tab_label: 'Estoque no Tiny',
        description: 'Lê o estoque de todas as variantes da Shopify, acha no Tiny o produto com o mesmo SKU e ' \
                     'faz um balanço no depósito Fullfillment Log+ do Tiny do e-commerce, deixando os dois iguais.',
        icon: 'fa-solid fa-boxes-stacked',
        frequency: 'A cada 10 minutos',
        service: 'CustomAutomations::TinyStockSync',
        # Liga/desliga na tela; nasce desligada (o Tiny vai virar a fonte da verdade do estoque).
        toggleable: true,
        enabled_by_default: false,
        options: { token_env: 'FERNANDA_FARAH_TINY_ECOMMERCE_TOKEN', deposit: 'Fullfillment Log+' },
        status_partial: 'custom_automations/routines/tiny_stock_sync_status',
        client_keys: %w[fernandafarah]
      },
      # Nasce desligada: a primeira rodada troca o estoque do local inteiro pelo saldo da 02.
      'tiny_store_stock_sync' => {
        title: 'Estoque da 02 → loja Belvedere na Shopify',
        tab_label: 'Estoque Belvedere',
        description: 'Deixa o estoque do local "Belvedere" na Shopify igual ao saldo de cada produto no Tiny da 02 (mesmo ' \
                     'SKU): entrada de nota soma, venda e transferência tiram, ajuste no Tiny também vale. Os outros ' \
                     'locais da Shopify não mudam.',
        icon: 'fa-solid fa-store',
        frequency: 'A cada 10 minutos',
        service: 'CustomAutomations::StoreStockSync',
        toggleable: true,
        enabled_by_default: false,
        options: { account_cnpj: '20203489000297', location_id: '111351529781' },
        status_partial: 'custom_automations/routines/tiny_store_stock_sync_status',
        client_keys: %w[fernandafarah]
      },
      # A rotina só atualiza a lista; as notas saem por clique (TinyTransfersController).
      'tiny_purchase_transfer' => {
        title: 'Compra atendida na 01 → transferência e entrada na 03',
        tab_label: 'Compra → 03',
        description: 'Lista as ordens de compra atendidas na 01 (ou informe uma à mão). Em cada uma você gera a nota de transferência, emite e dá entrada ' \
                     'na 03 pelo XML, com o estoque lançado.',
        icon: 'fa-solid fa-right-left',
        status_label: 'Nenhuma nota sai sozinha: cada passo só começa quando você clica na linha',
        run_label: 'Atualizar lista',
        service: 'CustomAutomations::PurchaseTransferSync',
        status_partial: 'custom_automations/routines/tiny_purchase_transfer_status',
        client_keys: %w[fernandafarah]
      },
      # A entrada é sozinha; o estoque, por clique ou pela chave de lançamento automático (TinyEntryNotesController). Também fica no app Shopify (módulo notas_entrada).
      'tiny_entry_notes' => {
        title: 'Notas de entrada entre 01 e 03',
        tab_label: 'Notas de Entrada',
        description: 'Acompanha as notas de saída da 01 e da 03. Transferência autorizada de uma para a outra, com a natureza ' \
                     '"Transferência de Produto Acabado entre filial", entra sozinha na filial de destino pelo XML: cada ' \
                     'produto é pesquisado pelo código e só é cadastrado se não existir mesmo. O estoque entra pelo botão ou, com o ' \
                     'lançamento automático ligado, logo depois da entrada.',
        icon: 'fa-solid fa-file-import',
        frequency: 'A cada 10 minutos',
        run_label: 'Verificar agora',
        service: 'CustomAutomations::EntryNoteSync',
        status_partial: 'custom_automations/routines/tiny_entry_notes_status',
        client_keys: %w[fernandafarah]
      },
      # Emite nota de verdade: nasce desligada. Desligada, a lista só atualiza por clique e cada pedido só anda por clique.
      'tiny_store_orders' => {
        title: 'Pedidos da Belvedere: Tiny da 03 → Tiny da 02',
        tab_label: 'Pedidos Belvedere',
        description: 'Pedido pago do site que a Shopify separou para o local "Belvedere" sai do Tiny da 03: é criado no Tiny da 02 com ' \
                     'os mesmos itens e valores, a nota é emitida, o pedido da 03 é cancelado e o da 02 fica como Enviado.',
        icon: 'fa-solid fa-shop',
        frequency: 'A cada 10 minutos',
        run_label: 'Atualizar lista',
        toggleable: true,
        enabled_by_default: false,
        service: 'CustomAutomations::StoreOrderSync',
        status_partial: 'custom_automations/routines/tiny_store_orders_status',
        client_keys: %w[fernandafarah]
      },
      # Sem rotina agendada: o tema da loja (snippets/ff-disponibilidade-loja.liquid) consulta o Widget::StoreAvailabilityController.
      'store_availability' => {
        title: 'Consultar Disponibilidade em loja',
        tab_label: 'Disponibilidade em loja',
        description: 'Na página de produto, abaixo do botão de comprar, a cliente abre "Consultar disponibilidade em loja", vê se a ' \
                     'peça está na loja física e chama a loja no WhatsApp com a mensagem pronta. A quantidade nunca aparece.',
        icon: 'fa-solid fa-location-dot',
        toggleable: true,
        enabled_by_default: true,
        toggle_off_confirm: 'Desligar? "Consultar disponibilidade em loja" some das páginas de produto em até 2 minutos.',
        options: { location_id: '111351529781' },
        status_partial: 'custom_automations/routines/store_availability_status',
        client_keys: %w[fernandafarah]
      },
      # Sem rotina agendada: é a ponte que o portal da Mushin usa para criar os cupons (ShopifyProxy). A chave desliga.
      # Também fica no app Shopify (módulo mushrooms).
      'mushrooms_portal' => {
        title: 'Mushrooms: cupons do portal de assinaturas',
        tab_label: 'Mushrooms',
        description: 'O portal tribe.bemushin.com cria pelo Convertria os cupons das trocas de Mushrooms: o cupom que deixa o ' \
                     'brinde de graça e, quando a cliente escolhe receber junto com a assinatura, o cupom de frete grátis só dela. ' \
                     'Também consulta os pedidos que usaram cada cupom. Tudo sai pelo app ConvertriaCRM da loja.',
        icon: 'fa-solid fa-ticket',
        toggleable: true,
        enabled_by_default: true,
        toggle_off_confirm: 'Desligar? O portal deixa de conseguir criar cupons até ligar de novo.',
        status_partial: 'custom_automations/routines/mushrooms_portal_status',
        client_keys: %w[mushin]
      }
    }.freeze

    module_function

    def routine(kind)
      ROUTINES[kind.to_s]
    end

    def routines_for(client)
      return {} if client.nil?

      key = normalize(client.name)
      ROUTINES.select { |_kind, config| config[:client_keys].include?(key) }
    end

    def kinds
      AUTOMATIONS.keys
    end

    def find(kind)
      AUTOMATIONS[kind.to_s]
    end

    def for_client(client)
      return {} if client.nil?

      key = normalize(client.name)
      AUTOMATIONS.select { |_kind, config| config[:client_keys].include?(key) }
    end

    def available?(client, kind)
      for_client(client).key?(kind.to_s)
    end

    def normalize(name)
      name.to_s.parameterize.delete('-')
    end
  end
end
