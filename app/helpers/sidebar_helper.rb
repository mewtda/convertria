# Menu lateral do painel num lugar só: grupos, itens, explicação curta de cada um e quando ficam ativos.
# A sidebar e a busca de telas do cabeçalho ("Buscar telas...") leem daqui, então um item novo entra nos dois.
# As explicações somem com o "Modo resumido" (classe crm-nav-compact no <html>, guardada no navegador).
module SidebarHelper
  # soon: aparece no menu com "Em breve"; só administradores conseguem abrir.
  Item = Struct.new(:label, :desc, :icon, :url, :active, :target, :soon, keyword_init: true)
  Group = Struct.new(:label, :desc, :icon, :items, keyword_init: true) do
    def active? = items.any?(&:active)
  end

  def crm_nav_sections(user)
    return [nav_item('Meus Eventos', 'Visitas e vendas vindas do seu link', 'fa-chart-line',
                     events_path(utm_code: user.utm_code), path_starts?(events_path))] if user.profile_id == Profile::AFFILIATE

    sections = [
      nav_item('Resumo do site', 'Visitas, vendas e conversão num só lugar', 'fa-gauge-high', crm_path, current_page?(crm_path))
    ]
    sections << analytics_group(user)
    sections << store_group
    sections << messages_group
    sections << automations_group
    sections << capture_group
    sections << account_group(user)
    sections << admin_group(user) if user.admin?
    sections.compact
  end

  # Lista plana para a busca de telas do cabeçalho (com a explicação, que também é pesquisada).
  def crm_nav_search_items(user)
    crm_nav_sections(user).flat_map { |entry| entry.is_a?(Group) ? entry.items : [entry] }
                          .reject { |item| item.soon && !user.admin? }
                          .map { |item| { label: item.label, url: item.url, icon: "fa-solid #{item.icon}", desc: item.desc } }
  end

  private

  def nav_item(label, desc, icon, url, active = false, target: nil, soon: false)
    Item.new(label:, desc:, icon:, url:, active: active ? true : false, target:, soon:)
  end

  def path_starts?(path) = request.path.start_with?(path)

  def analytics_group(user)
    items = [nav_item('Tráfego do site', 'De onde vêm as visitas e o que fazem no site', 'fa-chart-line',
                      tracking_dashboard_path, current_page?(tracking_dashboard_path))]
    if user.admin? || user.client.present?
      items += [
        nav_item('Vendas e metas', 'Faturamento do mês contra a meta, ROAS e CAC', 'fa-chart-pie',
                 sales_dashboard_path, current_page?(sales_dashboard_path)),
        nav_item('Metas', 'Defina o objetivo de faturamento do mês', 'fa-bullseye', edit_goal_path, current_page?(edit_goal_path)),
        nav_item('Custos', 'Gastos com anúncios e outros custos', 'fa-money-bill-wave', ad_costs_path, path_starts?(ad_costs_path))
      ]
    end
    Group.new(label: 'Análises', desc: 'Números do site e das vendas', icon: 'fa-chart-simple', items:)
  end

  def store_group
    Group.new(label: 'Loja', desc: 'Pedidos, clientes e produtos da Shopify', icon: 'fa-store', items: [
      nav_item('Pedidos', 'Todos os pedidos da loja', 'fa-box', orders_path, path_starts?(orders_path)),
      nav_item('Clientes', 'Quem já comprou, com histórico e contato', 'fa-address-book', customers_path,
               request.path == customers_path),
      nav_item('Produtos', 'Catálogo, estoque e custo de cada item', 'fa-bag-shopping', products_path, path_starts?(products_path)),
      nav_item('Matriz RFM', 'Clientes por frequência, valor e última compra', 'fa-table-cells-large', rfm_customers_path,
               path_starts?(rfm_customers_path)),
      nav_item('Tabelas de medidas', 'Provador "Descubra seu tamanho" nos produtos', 'fa-ruler-horizontal', size_charts_path,
               path_starts?(size_charts_path)),
      nav_item('Favoritos', 'O que as clientes salvam na bandeirinha dos produtos', 'fa-bookmark', wishlists_path,
               path_starts?(wishlists_path))
    ])
  end

  def messages_group
    email_active = path_starts?(email_templates_path) || path_starts?('/crm/email_configuration') ||
                   path_starts?(email_suppressions_path)
    Group.new(label: 'Mensagens', desc: 'Chat, campanhas de e-mail e WhatsApp', icon: 'fa-paper-plane', items: [
      nav_item('Chat', 'Converse com os clientes pelo WhatsApp da loja', 'fa-comments', chats_path, path_starts?(chats_path),
               soon: true),
      nav_item('Campanhas', 'Disparos de e-mail e WhatsApp para uma lista', 'fa-bullhorn', campaigns_path, path_starts?(campaigns_path)),
      nav_item('Segmentos e listas', 'Grupos de clientes para usar nas campanhas', 'fa-layer-group', segments_path,
               path_starts?(segments_path)),
      nav_item('Modelos de e-mail', 'Layouts dos e-mails', 'fa-envelope-open-text', email_templates_path, email_active),
      nav_item('Modelos de WhatsApp', 'Mensagens aprovadas pela Meta', 'fa-comment-dots', whatsapp_templates_path,
               path_starts?(whatsapp_templates_path))
    ])
  end

  def automations_group
    Group.new(label: 'Automações', desc: 'Mensagens que saem sozinhas', icon: 'fa-robot', items: [
      nav_item('Funis', 'Sequências automáticas de e-mail e WhatsApp', 'fa-diagram-project', flows_path,
               path_starts?(flows_path)),
      nav_item('Automações', 'Carrinho abandonado, rastreio e cashback', 'fa-robot', automations_path, path_starts?(automations_path)),
      nav_item('Personalizadas', 'Rotinas feitas sob medida para a sua loja', 'fa-wand-magic-sparkles', custom_automations_path,
               path_starts?(custom_automations_path)),
      nav_item('Avise-me', 'Avisa o cliente quando o produto volta ao estoque', 'fa-bell', back_in_stock_path,
               path_starts?(back_in_stock_path))
    ])
  end

  def capture_group
    Group.new(label: 'Captação', desc: 'Novos contatos e vendas', icon: 'fa-bullseye', items: [
      nav_item('Pop-up', 'Captura e-mail e telefone de quem visita o site', 'fa-window-restore', edit_popup_path,
               path_starts?('/crm/popup')),
      nav_item('Landing pages', 'Páginas de lançamento e drops', 'fa-rocket', landing_pages_path, path_starts?(landing_pages_path)),
      nav_item('Afiliados', 'Parceiros e o que cada um vendeu', 'fa-user-group', affiliates_path, path_starts?(affiliates_path))
    ])
  end

  def account_group(user)
    href = settings_href_for(user)
    return unless href

    active = [href, href.delete_suffix('/edit')].include?(request.path)
    Group.new(label: 'Conta', desc: 'Dados da loja e integrações', icon: 'fa-gear', items: [
      nav_item('Configurações', 'Dados da loja, plano e usuários', 'fa-sliders', href, active),
      nav_item('Integrações', 'Shopify, Nuvemshop, WhatsApp, Meta Ads, Google Ads e Tiny', 'fa-plug',
               store_integrations_path, path_starts?(store_integrations_path))
    ])
  end

  def admin_group(user)
    settings = settings_href_for(user)
    clients_active = path_starts?(clients_path) && ![settings, settings&.delete_suffix('/edit')].include?(request.path)
    Group.new(label: 'Administrador', desc: 'Só para a equipe Mewtda', icon: 'fa-user-shield', items: [
      nav_item('Usuários', 'Quem acessa o painel', 'fa-user', users_path, path_starts?(users_path)),
      nav_item('Clientes', 'Lojas cadastradas, planos e integrações', 'fa-building', clients_path, clients_active),
      busca_frete_item,
      nav_item('Perfis', 'Permissões de cada tipo de usuário', 'fa-id-badge', profiles_path, path_starts?(profiles_path)),
      nav_item('Sidekiq', 'Filas de tarefas em segundo plano', 'fa-bolt', '/crm/sidekiq', target: '_blank'),
      nav_item('Try-On Virtual', 'Teste da prova virtual por imagem', 'fa-wand-magic-sparkles', try_on_index_path,
               path_starts?(try_on_index_path))
    ].compact)
  end

  def busca_frete_item
    return unless BuscaFrete.enabled?

    nav_item('Busca Frete', 'Lojas que usam o app de frete', 'fa-truck', busca_frete_admin_clients_path,
             path_starts?(busca_frete_admin_clients_path))
  end

  def settings_href_for(user)
    return edit_settings_path unless user.admin?

    session[:selected_client_id].presence && edit_client_path(session[:selected_client_id])
  end
end
