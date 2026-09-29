class CreateBuscaFreteTables < ActiveRecord::Migration[7.2]
  def change
    create_table :busca_frete_clients do |t|
      t.string :shop_domain, null: false
      t.text :access_token
      t.string :scopes
      t.string :shop_name
      t.string :shop_email
      t.boolean :dev_store, null: false, default: false
      t.string :status, null: false, default: 'pending_plan'
      t.string :plan_key
      t.integer :quota_limit, null: false, default: 0
      t.integer :quotes_used, null: false, default: 0
      t.datetime :cycle_started_at
      t.datetime :cycle_ends_at
      t.string :subscription_gid
      t.string :pending_plan_key
      t.datetime :alert_80_sent_at
      t.datetime :alert_100_sent_at
      t.datetime :installed_at
      t.datetime :uninstalled_at
      t.timestamps
    end
    add_index :busca_frete_clients, :shop_domain, unique: true
    add_index :busca_frete_clients, :status

    create_table :busca_frete_settings do |t|
      t.references :client, null: false, index: { unique: true },
                            foreign_key: { to_table: :busca_frete_clients, on_delete: :cascade }
      t.string :origin_cep
      t.integer :extra_days, null: false, default: 0
      t.decimal :extra_price_fixed, precision: 10, scale: 2, null: false, default: 0
      t.decimal :extra_price_percent, precision: 6, scale: 2, null: false, default: 0
      t.jsonb :hidden_services, null: false, default: []
      t.jsonb :service_renames, null: false, default: {}
      t.string :display_mode, null: false, default: 'all'
      t.decimal :free_shipping_threshold, precision: 10, scale: 2
      t.string :free_shipping_label, null: false, default: 'Frete grátis'
      t.string :delivery_format, null: false, default: 'days'
      t.boolean :include_cart_on_product, null: false, default: false
      t.decimal :default_weight_kg, precision: 8, scale: 3, null: false, default: 0.3
      t.decimal :default_length_cm, precision: 8, scale: 1, null: false, default: 16
      t.decimal :default_width_cm, precision: 8, scale: 1, null: false, default: 11
      t.decimal :default_height_cm, precision: 8, scale: 1, null: false, default: 2
      t.string :drawer_title, null: false, default: 'Calcular frete'
      t.string :drawer_button_text, null: false, default: 'Calcular'
      t.string :drawer_primary_color, null: false, default: '#1A7FE0'
      t.string :drawer_text_color, null: false, default: '#FFFFFF'
      t.integer :drawer_border_radius, null: false, default: 8
      t.timestamps
    end

    create_table :busca_frete_provider_credentials do |t|
      t.references :client, null: false, foreign_key: { to_table: :busca_frete_clients, on_delete: :cascade }
      t.string :provider, null: false
      t.boolean :enabled, null: false, default: false
      t.string :environment, null: false, default: 'production'
      t.text :credentials
      t.jsonb :known_services, null: false, default: []
      t.datetime :last_test_at
      t.boolean :last_test_ok
      t.string :last_test_message
      t.timestamps
    end
    add_index :busca_frete_provider_credentials, %i[client_id provider], unique: true

    create_table :busca_frete_quote_attempts do |t|
      t.references :client, null: false, index: false,
                            foreign_key: { to_table: :busca_frete_clients, on_delete: :cascade }
      t.string :origin, null: false
      t.string :destination_cep
      t.jsonb :items, null: false, default: []
      t.decimal :invoice_value, precision: 12, scale: 2
      t.string :outcome, null: false
      t.boolean :counted, null: false, default: false
      t.jsonb :options_returned, null: false, default: []
      t.integer :options_count, null: false, default: 0
      t.integer :duration_ms
      t.string :visitor_hash
      t.text :error_message
      t.timestamps
    end
    add_index :busca_frete_quote_attempts, %i[client_id created_at]
    add_index :busca_frete_quote_attempts, %i[client_id outcome]

    create_table :busca_frete_quote_attempt_providers do |t|
      t.references :quote_attempt, null: false,
                                   foreign_key: { to_table: :busca_frete_quote_attempts, on_delete: :cascade }
      t.string :provider, null: false
      t.boolean :ok, null: false, default: false
      t.integer :http_status
      t.integer :duration_ms
      t.integer :services_count, null: false, default: 0
      t.jsonb :raw_services, null: false, default: []
      t.text :error_message
      t.timestamps
    end

    create_table :busca_frete_custom_plans do |t|
      t.references :client, null: false, foreign_key: { to_table: :busca_frete_clients, on_delete: :cascade }
      t.integer :quota_limit, null: false
      t.decimal :price_usd, precision: 10, scale: 2, null: false
      t.bigint :created_by_user_id
      t.string :status, null: false, default: 'offered'
      t.text :confirmation_url
      t.timestamps
    end
  end
end
