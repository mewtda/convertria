module Shipping
  # O que o tema precisa para desenhar o widget, no metafield convertria.frete da loja. As opções fixas e as taxas de
  # backup vão junto: se o Convertria não responder, o widget mostra essas.
  class Storefront
    KEY = 'frete'.freeze

    def self.payload(setting)
      { ativo: setting.widget_active?, url: setting.quote_url, token: setting.public_token,
        titulo: setting.title, botao: setting.button_text, cor: setting.accent_color,
        produto: setting.show_on_product?, carrinho: setting.show_on_cart?,
        fixas: setting.fixed_rates.map { |r| { nome: r['name'], preco: r['price'], gratis_de: r['free_from'], prazo: r['deadline'] } },
        backup: setting.backup_rates.map { |r| { nome: r['name'], preco: r['price'], dias: r['days'], regiao: r['region'] } } }
    end

    def self.publish!(setting) = VariantMedia::ShopifyApi.new(setting.client).save_shop_setting(KEY, payload(setting))
  end
end
