require 'sidekiq/web'

Rails.application.routes.draw do
  get '/health', to: ->(env) { HealthCheck.call(env) }

  # Em app.convertria.com.br (só o painel) a raiz vai direto para o login; nos outros hosts
  # abre a landing pública. O painel fica em /crm.
  constraints(->(req) { req.host.start_with?('app.') }) do
    get '/', to: redirect('/crm'), as: nil
  end
  # Busca Frete: no `shopify app dev` a application_url é a raiz do túnel.
  if Rails.env.development? && BuscaFrete.enabled?
    get '/', to: redirect { |_params, req| "/busca_frete/app?#{req.query_string}" },
             constraints: ->(req) { req.query_parameters['shop'].present? && req.query_parameters['host'].present? }
    post '/webhooks', to: 'busca_frete/webhooks#create'
  end

  root to: 'home#index'
  get 'site', to: redirect('/')

  # Páginas públicas de produto (mesma família visual da landing)
  get 'sua-loja',     to: 'home#sites', as: :sua_loja
  get 'app',          to: 'home#app_page', as: :app_page
  get 'meu-crm',      to: 'home#crm_page', as: :meu_crm

  # Política de privacidade usada nos apps (lojas da Apple/Google exigem URL pública)
  get 'privacidade',  to: 'home#privacy', as: :privacy
  get 'privacy',      to: redirect('/privacidade?locale=en')

  # O Pode Trocar (ex-Quero Trocar) agora tem site próprio
  get 'quero-trocar', to: redirect('https://www.podetrocar.com.br/')

  if BuscaFrete.enabled?
    scope '/busca_frete', module: 'busca_frete', as: 'busca_frete' do
      post 'proxy/quote', to: 'proxy#quote'
      get 'proxy/settings', to: 'proxy#settings'
      post 'app/webhooks', to: 'webhooks#create'
      get 'privacidade', to: 'pages#privacy', as: :privacy

      namespace :app, path: 'app' do
        get 'bounce', to: 'bounce#show'
        get '/', to: 'home#show', as: :home
        get 'plans', to: 'plans#index'
        post 'plans/:plan_key', to: 'plans#subscribe', as: :subscribe
        get 'providers', to: 'providers#index'
        post 'providers/:provider', to: 'providers#update', as: :provider
        post 'providers/:provider/test', to: 'providers#test', as: :provider_test
        get 'rules', to: 'rules#edit'
        post 'rules', to: 'rules#update'
        get 'appearance', to: 'appearance#edit'
        post 'appearance', to: 'appearance#update'
        get 'installation', to: 'installation#show'
        get 'attempts', to: 'attempts#index'
        get 'attempts/:id', to: 'attempts#show', as: :attempt
      end
    end
  end

  namespace :integrations do
    match 'shopify/events', to: 'shopify_events#create', via: [:post, :options]
    post 'emails', to: 'emails#create'
    post 'shopify/graphql', to: 'shopify#graphql'
  end

  # Botão da mensagem de recuperação de carrinho (API Oficial): leva ao checkout com o cupom aplicado.
  get 'carrinho/:slug', to: 'cart_recovery_links#show', as: :cart_recovery_link, constraints: { slug: /[a-z0-9]+/ }
  # Botão "Quero saber das novidades" da mensagem de pedido confirmado.
  get 'novidades/:slug', to: 'order_confirmation_links#show', as: :order_confirmation_link, constraints: { slug: /[a-z0-9]+/ }

  post 'webhooks/ses', to: 'webhooks/ses#create'
  # Situação de pedido mudou no Tiny de uma empresa (Venda entre filiais → compra). O token é o id assinado da conta.
  post 'webhooks/tiny/:token', to: 'webhooks/tiny#create', as: :tiny_webhook
  # App próprio da loja aberto dentro do admin da Shopify (Pré-venda) e os webhooks de pedido dele.
  post 'webhooks/shopify', to: 'webhooks/shopify#create', as: :shopify_webhooks
  # Cada cliente tem o seu app: /shopify/apps/<slug> é o App URL dele, com os módulos que ele tem ligados.
  get 'shopify/app', to: 'shopify/app#legacy', as: :shopify_app_legacy # endereço antigo: manda para o do cliente
  scope 'shopify/apps/:client_slug', as: :shopify_app do
    get '/', controller: 'shopify/app', action: :show
    scope 'pre-venda', controller: 'shopify/pre_sale', as: :pre_sale do
      get  '/',               action: :products_page
      get  'vendas',          action: :sales_page,   as: :sales
      get  'relatorios',      action: :reports_page, as: :reports
      get  'configuracoes',   action: :settings_page, as: :settings
      get  'dados/configuracoes',  action: :settings_data, as: :settings_data
      post 'dados/configuracoes',  action: :save_settings, as: :save_settings
      get  'estado',          action: :state,        as: :state
      get  'produtos/:id',    action: :product,      as: :product
      post 'produtos/:id',    action: :save,         as: :save
      get  'dados/vendas',    action: :sales_data,   as: :sales_data
      post 'pedidos/:order_id/atendimento', action: :set_outcome, as: :set_outcome
      get  'dados/relatorio', action: :report_data,  as: :report_data
      get  'exportar',        action: :export_link,  as: :export_link
      get  'planilha/:token', action: :download,     as: :download
    end
    scope 'notas-de-entrada', controller: 'shopify/entry_notes', as: :entry_notes do
      get  '/',               action: :page
      get  'dados',           action: :data,    as: :data
      post ':id/passo/:step', action: :run,     as: :run
      post ':id/conferencia', action: :resolve, as: :resolve
      post ':id/ignorar',     action: :ignore,  as: :ignore
      post ':id/estoque-lancado', action: :stock_posted, as: :stock_posted
      post 'estoque-automatico', action: :auto_stock, as: :auto_stock
    end
    scope 'mushrooms', controller: 'shopify/mushrooms', as: :mushrooms do
      get  '/',              action: :page
      get  'dados',          action: :data,   as: :data
      post 'ligar-desligar', action: :toggle, as: :toggle
    end
    scope 'venda-entre-filiais', controller: 'shopify/branch_orders', as: :branch_orders do
      get  '/',               action: :page
      get  'dados',           action: :data,    as: :data
      post 'ligar-desligar',  action: :toggle,  as: :toggle
      post 'verificar',       action: :refresh, as: :refresh
      post ':id/gerar',       action: :run,     as: :run
      post ':id/conferencia', action: :resolve, as: :resolve
      post ':id/ignorar',     action: :ignore,  as: :ignore
    end
    scope 'imagens-por-variacao', controller: 'shopify/variant_images', as: :variant_images do
      get  '/',                     action: :page
      get  'dados',                 action: :data,          as: :data
      post 'configuracoes',         action: :save_settings, as: :settings
      get  'produtos',              action: :products,      as: :products
      get  'produtos/:id',          action: :product,       as: :product
      post 'produtos/:id',          action: :save,          as: :save
      get  'produtos/:id/sugestao', action: :suggest,       as: :suggest
      post 'em-massa',              action: :bulk,          as: :bulk
      post 'historico',             action: :save_history,  as: :history
    end
    scope 'variantes-na-colecao', controller: 'shopify/collection_variants', as: :collection_variants do
      get  '/',             action: :page
      get  'dados',         action: :data,          as: :data
      post 'configuracoes', action: :save_settings, as: :settings
    end
    scope 'frete', controller: 'shopify/shipping', as: :shipping do
      get  '/',             action: :page
      get  'dados',         action: :data,          as: :data
      post 'configuracoes', action: :save_settings, as: :settings
      post 'ligar',         action: :toggle,        as: :toggle
      post 'simular',       action: :simulate,      as: :simulate
    end
    scope 'favoritos', controller: 'shopify/wishlists', as: :wishlists do
      get  '/',             action: :page, tab: 'painel'
      get  'produtos',      action: :page, tab: 'produtos', as: :products
      get  'clientes',      action: :page, tab: 'clientes', as: :customers
      get  'dados/:report', action: :data, as: :data
    end
    scope 'tabela-de-medidas', controller: 'shopify/size_charts', as: :size_charts do
      get  '/',             action: :page, tab: 'painel'
      get  'tabelas',       action: :page, tab: 'tabelas', as: :tables
      get  'dados/:report', action: :data,   as: :data
      post 'ativo',         action: :toggle, as: :toggle
    end
    scope 'de-volta-ao-estoque', controller: 'shopify/back_in_stock', as: :back_in_stock do
      get  '/',               action: :page, tab: 'painel'
      get  'produtos',        action: :page, tab: 'produtos',  as: :products
      get  'pedidos',         action: :page, tab: 'pedidos',   as: :requests
      get  'avisos',          action: :page, tab: 'avisos',    as: :notifications
      get  'receita',         action: :page, tab: 'receita',   as: :revenue
      get  'dados/:report',   action: :data,        as: :data
      post 'ativo',           action: :toggle,      as: :toggle
      get  'exportar',        action: :export_link, as: :export_link
      get  'planilha/:token', action: :download,    as: :download
    end
  end
  # Opções de frete no checkout da Shopify (CarrierService do módulo Frete).
  post 'shopify/frete/:token', to: 'shopify/shipping_rates#create', as: :shopify_shipping_rates
  # Loja Nuvemshop (app "Mewtda CRM"): retorno da instalação, avisos e os três webhooks da LGPD
  # cadastrados no Portal de Parceiros.
  get  'nuvemshop/callback', to: 'nuvemshop_auth#callback', as: :nuvemshop_callback
  post 'webhooks/nuvemshop', to: 'webhooks/nuvemshop#create', as: :nuvemshop_webhooks
  post 'webhooks/nuvemshop/store_redact', to: 'webhooks/nuvemshop#store_redact'
  post 'webhooks/nuvemshop/customers_redact', to: 'webhooks/nuvemshop#customers_redact'
  post 'webhooks/nuvemshop/customers_data_request', to: 'webhooks/nuvemshop#customers_data_request'
  # Webhook da API Oficial do WhatsApp: status das mensagens (entregue, lida, falhou).
  get  'webhooks/whatsapp', to: 'webhooks/whatsapp_cloud#verify', as: :whatsapp_cloud_webhook
  post 'webhooks/whatsapp', to: 'webhooks/whatsapp_cloud#create'

  namespace :widget do
    get  'popup/config',      to: 'popup#show_config'
    post 'popup/submissions', to: 'popup#create_submission'
    get  'size_chart/config',    to: 'size_chart#show_config'
    post 'size_chart/open',      to: 'size_chart#open'
    post 'size_chart/recommend', to: 'size_chart#recommend'
    post 'size_chart/select',    to: 'size_chart#pick'
    post 'frete/cotacao',        to: 'shipping#quote'
    post 'wishlist/sync',        to: 'wishlist#sync'
    post 'wishlist/event',       to: 'wishlist#event'
    get  'back_in_stock/config', to: 'back_in_stock#show_config'
    post 'back_in_stock/alerts', to: 'back_in_stock#create_alert'
    get  'back_in_stock/descadastrar/:token', to: 'back_in_stock_unsubscribes#show', as: :back_in_stock_unsubscribe
    post 'back_in_stock/descadastrar/:token', to: 'back_in_stock_unsubscribes#create'
    get  'descadastrar/:token', to: 'email_unsubscribes#show', as: :email_unsubscribe
    post 'descadastrar/:token', to: 'email_unsubscribes#create'
  end

  scope '/crm' do
    devise_for :user, skip: [:registrations], controllers: { sessions: 'users/sessions', passwords: 'users/passwords' }
    scope '/user/codigo', controller: 'users/login_codes' do
      get  '/', action: :show, as: :user_login_code
      post '/', action: :create
      post 'reenviar', action: :resend, as: :resend_user_login_code
    end

    if BuscaFrete.enabled?
      namespace :busca_frete, path: 'busca_frete', module: 'busca_frete/admin', as: 'busca_frete_admin' do
        resources :clients, only: %i[index show] do
          member do
            post :custom_plans, action: :create_custom_plan
            post :sync
          end
        end
      end
    end

    authenticate :user do
      mount Sidekiq::Web => '/sidekiq'
    end

    resources :try_on, only: [:index, :create] do
      collection do
        get :status
      end
    end

    resources :clients do
      resources :tiny_accounts, except: %i[index show] do
        post :connect, on: :member
      end
    end

    get 'tiny/callback', to: 'tiny_accounts#callback', as: :tiny_callback

    resources :automations, only: [] do
      resources :actions, controller: 'automation_actions', only: :index do
        post :resend, on: :member
      end
    end

    get 'campaigns', to: redirect('/crm/automations'), as: nil
    get 'campaigns/:id', to: redirect('/crm/automations/%{id}/actions'), as: nil

    patch 'tabelas-de-medidas/provador', to: 'size_charts#update_settings', as: :size_chart_settings
    post  'tabelas-de-medidas/importar', to: 'size_charts#import_defaults', as: :import_size_charts
    resources :size_charts, path: 'tabelas-de-medidas', except: :show
    get 'favoritos', to: 'wishlists#index', as: :wishlists
    get   'chat',                     to: 'chats#index', as: :chats
    get   'chat/poll',                to: 'chats#poll',  as: :poll_chats
    post  'chat/start',               to: 'chats#start', as: :start_chats
    post  'chat/:id/messages',        to: 'chats#create_message', as: :chat_messages
    patch 'chat/:id/assign',          to: 'chats#assign', as: :assign_chat
    patch 'chat/:id/close',           to: 'chats#close',  as: :close_chat
    patch 'chat/:id/reopen',          to: 'chats#reopen', as: :reopen_chat
    patch 'chat/:id/tags',            to: 'chats#tags',   as: :tags_chat
    get   'chat/:id/media/:message_id', to: 'chats#media', as: :chat_media
    resources :whatsapp_quick_replies, path: 'chat/respostas-rapidas', only: %i[create destroy]
    get   'automations',                    to: 'automations#index',           as: :automations
    get   'automations/tracking',           to: 'automations#edit_tracking',   as: :edit_tracking_automation
    patch 'automations/tracking',           to: 'automations#update_tracking', as: :tracking_automation
    get   'automations/cashback',           to: 'automations#edit_cashback',   as: :edit_cashback_automation
    patch 'automations/cashback',           to: 'automations#update_cashback', as: :cashback_automation
    get   'automations/cart-recovery',      to: 'automations#edit_cart_recovery',   as: :edit_cart_recovery_automation
    patch 'automations/cart-recovery',      to: 'automations#update_cart_recovery', as: :cart_recovery_automation
    get   'automations/cart-recovery/data', to: 'automations#cart_recovery_data',
                                            as: :cart_recovery_data_automation
    post  'automations/cart-recovery/data/:id/resend', to: 'automations#resend_cart_recovery',
                                                       as: :resend_cart_recovery_automation

    get   'automations/order-confirmation', to: 'order_confirmations#edit', as: :edit_order_confirmation_automation
    patch 'automations/order-confirmation', to: 'order_confirmations#update', as: :order_confirmation_automation
    get   'automations/order-confirmation/export', to: 'order_confirmations#export',
                                                   as: :export_order_confirmation_automation
    post  'automations/order-confirmation/deliveries/:id/resend', to: 'order_confirmations#resend',
                                                                  as: :resend_order_confirmation_automation

    resources :tiny_transfers, path: 'custom-automations/transferencias', only: %i[create destroy] do
      member do
        post 'passo/:step', action: :run, as: :run
        post :ignore
        post :resolve
        post :check_stock
      end
    end

    resources :tiny_entry_notes, path: 'custom-automations/notas-de-entrada', only: [] do
      post :auto_stock, path: 'estoque-automatico', on: :collection
      member do
        post 'passo/:step', action: :run, as: :run
        post :resolve
        post :ignore
        post :stock_posted, path: 'estoque-lancado'
      end
    end

    resources :tiny_branch_orders, path: 'custom-automations/venda-entre-filiais', only: [] do
      member do
        post :run, path: 'gerar'
        post :resolve
        post :ignore
      end
    end

    resources :custom_automations, path: 'custom-automations', only: [:index, :new, :create, :show] do
      collection do
        post 'rotinas/:kind/rodar', action: :run_routine, as: :run_routine
        post 'rotinas/:kind/ligar-desligar', action: :toggle_routine, as: :toggle_routine
        get 'rotinas/:kind/configurar', action: :edit_routine, as: :edit_routine
        patch 'rotinas/:kind', action: :update_routine, as: :update_routine
        get 'rotinas/:kind/previa', action: :preview_routine, as: :preview_routine
        get 'estoque/andamento', action: :stock_sync_status, as: :stock_sync_status
      end
      member do
        get  :spreadsheet
        post :emit
        post :discard
      end
    end

    resources :events, only: [:index] do
      collection do
        get  'session/:session_id', action: :session_detail, as: :session
        post 'generate_link',       action: :generate_link,  as: :generate_link
      end
    end

    resources :affiliates do
      collection do
        get   'configuracoes', action: :edit_settings,   as: :settings
        patch 'configuracoes', action: :update_settings, as: nil
      end
    end

    post 'update_selected_client', to: 'clients#update_selected_client'
    get '/', to: 'site_summary#index', as: :crm
    # A tela Trackeamento site saiu (os eventos do pixel não são mais gravados); links antigos caem no Resumo.
    get 'trackeamento', to: redirect('/crm'), as: nil
    get 'dashboard', to: redirect('/crm'), as: nil

    get 'clients/:id/shopify/auth', to: 'shopify_auth#auth', as: :client_shopify_auth
    get '/shopify/callback', to: 'shopify_auth#callback'
    get 'clients/:id/nuvemshop/auth', to: 'nuvemshop_auth#auth', as: :client_nuvemshop_auth

    get    'clients/:id/google_ads/connect', to: 'google_ads#connect', as: :client_google_ads_connect
    get    'google_ads/callback', to: 'google_ads#callback', as: :google_ads_callback
    delete 'clients/:id/google_ads/disconnect', to: 'google_ads#disconnect', as: :client_google_ads_disconnect

    get  'vendas',               to: 'sales_dashboard#index', as: :sales_dashboard
    get  'vendas/export_xlsx',   to: 'sales_dashboard#export_xlsx',   as: :export_xlsx_sales_dashboard
    post 'vendas/sync_ad_costs', to: 'sales_dashboard#sync_ad_costs', as: :sync_ad_costs_sales_dashboard
    post 'vendas/process_now',   to: 'sales_dashboard#process_now',   as: :process_now_sales_dashboard
    get  'vendas/orders_for_day', to: 'sales_dashboard#orders_for_day', as: :orders_for_day_sales_dashboard
    get  'vendas/devolucoes',     to: 'sales_dashboard#returns',        as: :returns_sales_dashboard
    patch 'vendas/locations',     to: 'sales_dashboard#update_locations', as: :locations_sales_dashboard

    resources :ad_costs, except: [:show]
    resource :goal, only: %i[edit update]
    resource :popup, only: %i[edit update]
    resources :landing_pages, path: 'landing-pages' do
      post :sync_products, on: :member
    end
    get 'popup/cadastros', to: 'popups#submissions', as: :submissions_popup

    get 'de-volta-ao-estoque/desempenho', to: 'back_in_stock_performance#show', as: :back_in_stock_performance
    get 'de-volta-ao-estoque/desempenho/exportar', to: 'back_in_stock_performance#export', as: :export_back_in_stock_performance
    resource :back_in_stock, path: 'de-volta-ao-estoque', controller: 'back_in_stock', only: %i[show create update] do
      patch :regenerate_token, path: 'novo-token'
      patch 'alertas/:alert_id/cancelar', action: :cancel_alert, as: :cancel_alert
    end

    resources :email_templates, except: [:show] do
      collection do
        post :preview
        post :send_test
        post :upload_image
        get :shopify_collections, path: 'colecoes'
        get :collection_products, path: 'produtos-da-colecao'
      end
    end
    resources :whatsapp_templates, path: 'modelos-whatsapp', only: [:index] do
      collection do
        post :sync, path: 'atualizar'
        post :enable_insights, path: 'ativar-insights'
      end
    end
    resources :email_suppressions, path: 'lista-de-recusa', only: %i[index create destroy]
    get 'campanhas/desempenho', to: 'campaign_performance#show', as: :campaign_performance
    resources :flows, path: 'funis', only: %i[index create edit update destroy] do
      member do
        post :activate
        post :pause
        post :duplicate
        get :runs, path: 'pessoas'
      end
    end
    resources :campaigns, path: 'campanhas', only: %i[index create edit update destroy] do
      member do
        get :preview
        get :details
        get :recipients
        get :deliveries, path: 'quem-recebeu'
        post :send_test
        post :send_test_whatsapp
        post :schedule
        post :cancel
        post :welcome, path: 'boas-vindas'
        post :add_message, path: 'mensagens'
        delete 'mensagens/:message_id', action: :remove_message, as: :remove_message
      end
    end
    resource :email_configuration, only: %i[edit update]
    post 'email_configuration/refresh', to: 'email_configurations#refresh_status', as: :refresh_email_configuration

    resource :settings, path: 'configuracoes', controller: 'settings', only: [:edit, :update]
    # Menu Integrações: cards por plataforma e a tela de cada uma (Shopify, Nuvemshop, WhatsApp...).
    resources :store_integrations, path: 'integracoes', only: %i[index show update], param: :provider
    # Addons: a equipe Mewtda liga e desliga os módulos do app Shopify de cada loja.
    patch 'integracoes/addons/:module', to: 'store_integrations#toggle_addon', as: :toggle_store_addon
    resource :account, path: 'minha-conta', controller: 'account', only: [:edit, :update] do
      get :limits, path: 'limites'
      get :invoice, path: 'fatura'
    end

    resources :orders, only: [:index] do
      collection do
        get :export_xlsx
      end
      member do
        get :details
      end
    end

    resources :products, only: [:index] do
      collection do
        get :export_xlsx
        get :forecast_xlsx, path: 'previsao-de-estoque.xlsx'
        post :sync_inventory, path: 'atualizar-estoque'
      end
    end

    resources :customers, only: [:index] do
      collection do
        get :export_xlsx
        get :rfm, path: 'matriz-rfm'
        post :add_to_list
      end
      member do
        get :details
      end
    end
    resources :segments, path: 'segmentos', except: [:show] do
      collection do
        get :templates, path: 'sugeridos'
        get :import_template, path: 'planilha-modelo'
        post :preview
      end
      member do
        post :recount
        post :duplicate
      end
    end

    resources :users do
      member do
        patch :reset_password
      end
    end
    resources :profiles

    resources :attempts, only: [:index] do
      collection do
        get :verify_attempts
      end
    end
  end

  # Landing pages públicas — /:path_prefix/:slug (ex.: /use1822/drop-01).
  # Fica por último pra nunca sombrear uma rota do app; prefixos reservados
  # (LandingPage::RESERVED_PREFIXES) são recusados no model e no controller.
  constraints(path_prefix: /[a-z0-9]+(?:-[a-z0-9]+)*/, slug: /[a-z0-9]+(?:-[a-z0-9]+)*/) do
    get  '/:path_prefix/:slug',      to: 'public_landing_pages#show', as: :public_landing_page
    post '/:path_prefix/:slug/lead', to: 'public_landing_pages#lead', as: :public_landing_page_lead
    post '/:path_prefix/:slug/break', to: 'public_landing_pages#break_chain', as: :public_landing_page_break
  end
end
