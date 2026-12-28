# Módulo "Frete" no app Shopify da Patogê, com o que ela já usava no CotaFrete. Entra desligado na loja e no checkout:
# faltam as credenciais dos Correios. Sem taxa de backup própria, como no CotaFrete: se os Correios falharem, fica o Econômico.
class EnableShippingModuleForPatoge < ActiveRecord::Migration[7.2]
  FIXED = [{ name: 'Econômico', price: 25.0, free_from: 899.0, deadline: '5 a 8 dias úteis' }].freeze

  def up
    execute <<~SQL
      UPDATE clients SET shopify_app_modules = array_append(shopify_app_modules, 'frete')
      WHERE slug = 'patoge' AND NOT ('frete' = ANY(shopify_app_modules))
    SQL
    # Os tokens não podem aparecer no log do deploy.
    suppress_messages { execute(<<~SQL) }
      INSERT INTO shipping_settings (client_id, public_token, checkout_token, origin_cep, correios_services, fixed_rates,
                                     default_height_cm, default_width_cm, default_length_cm, created_at, updated_at)
      SELECT id, #{connection.quote(SecureRandom.base58(24))}, #{connection.quote(SecureRandom.base58(36))}, '32433022',
             '["03220","03298","04804"]', #{connection.quote(FIXED.to_json)}, 5, 10, 12, now(), now()
      FROM clients WHERE slug = 'patoge'
      ON CONFLICT (client_id) DO NOTHING
    SQL
  end

  def down
    execute "UPDATE clients SET shopify_app_modules = array_remove(shopify_app_modules, 'frete') WHERE slug = 'patoge'"
  end
end
