# Módulo Frete do app da loja: configuração por cliente e o registro das cotações.
class CreateShippingModule < ActiveRecord::Migration[7.2]
  def change
    create_table :shipping_settings do |t|
      t.references :client, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.string  :public_token, null: false
      t.string  :checkout_token, null: false
      t.boolean :widget_active, default: false, null: false
      t.boolean :checkout_active, default: false, null: false
      t.string  :carrier_service_gid

      t.string  :origin_cep
      t.string  :correios_user
      t.text    :correios_access_code
      t.string  :correios_postcard
      t.jsonb   :correios_services, default: %w[03220 03298], null: false

      t.decimal :default_weight_kg, precision: 8, scale: 3, default: '0.3', null: false
      t.decimal :default_length_cm, precision: 8, scale: 1, default: '16.0', null: false
      t.decimal :default_width_cm, precision: 8, scale: 1, default: '11.0', null: false
      t.decimal :default_height_cm, precision: 8, scale: 1, default: '2.0', null: false
      t.string  :length_metafield, default: 'custom.comprimento', null: false
      t.string  :width_metafield, default: 'custom.largura', null: false
      t.string  :height_metafield, default: 'custom.altura', null: false

      t.integer :extra_days, default: 0, null: false
      t.decimal :extra_price_fixed, precision: 10, scale: 2, default: '0.0', null: false
      t.decimal :extra_price_percent, precision: 6, scale: 2, default: '0.0', null: false
      t.string  :display_mode, default: 'all', null: false
      t.string  :delivery_format, default: 'days', null: false
      t.jsonb   :fixed_rates, default: [], null: false
      t.jsonb   :backup_rates, default: [], null: false

      t.string  :title, default: 'Calcule o frete e o prazo', null: false
      t.string  :button_text, default: 'Calcular', null: false
      t.string  :accent_color, default: '#111111', null: false
      t.boolean :show_on_product, default: true, null: false
      t.boolean :show_on_cart, default: true, null: false
      t.timestamps
      t.index :public_token, unique: true
      t.index :checkout_token, unique: true
    end

    create_table :shipping_quotes do |t|
      t.references :client, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string  :source, null: false
      t.string  :outcome, null: false
      t.string  :cep
      t.jsonb   :options, default: [], null: false
      t.string  :error_message
      t.integer :duration_ms
      t.datetime :created_at, null: false
      t.index %i[client_id created_at]
      t.index :created_at
    end
  end
end
