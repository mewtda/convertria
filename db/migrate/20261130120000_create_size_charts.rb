# Tabela de medidas e provador de tamanho na página de produto da loja (script na loja, como o Avise-me).
# - size_charts: uma tabela por modelagem; cada linha é um tamanho com faixas de medidas do corpo em cm.
#   Ligada aos produtos pelo tipo de produto e pelas tags da Shopify (ou por id de produto).
# - size_chart_settings: liga/desliga, token público do script, texto do link e cor.
# - size_chart_events: aberturas e recomendações (para os números no painel).
class CreateSizeCharts < ActiveRecord::Migration[7.2]
  def change
    create_table :size_chart_settings do |t|
      t.references :client, null: false, foreign_key: true, index: { unique: true }
      t.string :public_token, null: false, index: { unique: true }
      t.boolean :active, null: false, default: false
      t.string :link_text, null: false, default: 'Descubra seu tamanho'
      t.string :accent_color, null: false, default: '#111111'
      t.timestamps
    end

    create_table :size_charts do |t|
      t.references :client, null: false, foreign_key: true
      t.string :name, null: false
      t.string :gender, null: false, default: 'feminino'
      t.jsonb :measures, null: false, default: []
      t.jsonb :rows, null: false, default: []
      t.jsonb :product_types, null: false, default: []
      t.jsonb :product_tags, null: false, default: []
      t.jsonb :product_ids, null: false, default: []
      t.boolean :active, null: false, default: true
      t.timestamps
    end

    create_table :size_chart_events do |t|
      t.references :client, null: false, foreign_key: true
      t.references :size_chart, foreign_key: { on_delete: :nullify }
      t.string :kind, null: false
      t.string :product_handle
      t.string :size
      t.jsonb :inputs, null: false, default: {}
      t.datetime :created_at, null: false
      t.index %i[client_id kind created_at]
    end
  end
end
