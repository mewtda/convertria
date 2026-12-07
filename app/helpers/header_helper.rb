module HeaderHelper
  # Lista de telas/menus buscáveis na navbar. Espelha manualmente as mesmas
  # condicionais de visibilidade de app/views/layouts/partials/_sidebar.html.erb
  # e do dropdown de usuário em _header.html.erb — não é gerada a partir deles,
  # então qualquer mudança de visibilidade de menu precisa ser replicada aqui.
  # Telas da busca do cabeçalho: os mesmos itens do menu lateral (SidebarHelper), com a explicação.
  def searchable_nav_items(user) = crm_nav_search_items(user)

  # Cliente que aparece no seletor da sidebar e no breadcrumb: o escolhido
  # pelo admin (session[:selected_client_id]) ou o do próprio lojista.
  def crm_current_client
    return current_user.client unless current_user.admin?

    @crm_current_client ||= Client.find_by(id: session[:selected_client_id]) if session[:selected_client_id].present?
  end

  # Quadradinho com a inicial do cliente, como os workspaces do ClickUp (mesmas
  # cores do Rainbow).
  WS_BADGE_HUES = %w[#ff5f6d #ffb347 #e6c800 #3ccf8e #5ab9ff #8f7cff #e17cff].freeze

  def ws_badge(name)
    name = name.to_s.strip.presence || '?'
    color = WS_BADGE_HUES[name.sum % WS_BADGE_HUES.size]
    content_tag(:span, name[0].upcase, class: 'crm-ws__badge', style: "background: #{color}")
  end

  PLATFORM_ICONS = {
    shopify: { icon: 'fa-brands fa-shopify', label: 'Shopify' },
    nuvemshop: { image: 'logos/nuvemshop.svg', label: 'Nuvemshop' }
  }.freeze

  # Ícone da plataforma da loja (Shopify, Nuvemshop) ao lado do nome do cliente.
  def platform_icon(client)
    platform = PLATFORM_ICONS[client&.platform]
    return ''.html_safe unless platform

    if platform[:image]
      return image_tag(platform[:image], class: "crm-platform-icon crm-platform-icon--#{client.platform}",
                                         alt: platform[:label], title: platform[:label])
    end

    content_tag(:i, '', class: "#{platform[:icon]} crm-platform-icon crm-platform-icon--#{client.platform}",
                        title: platform[:label], 'aria-label': platform[:label], role: 'img')
  end
end
