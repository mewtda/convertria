# Apps da Shopify criados a partir de 01/12/2026 só aceitam token offline que expira (1 hora), renovado
# com um refresh token (90 dias). Lojas antigas continuam com o token que não expira (refresh em branco).
class AddShopifyExpiringTokensToClients < ActiveRecord::Migration[7.2]
  def change
    add_column :clients, :shopify_refresh_token, :text
    add_column :clients, :shopify_token_expires_at, :datetime
    add_column :clients, :shopify_refresh_token_expires_at, :datetime
  end
end
