# Cliques no link do botão da mensagem de recuperação de carrinho (/carrinho/:slug).
class AddLinkClicksToAbandonedCheckouts < ActiveRecord::Migration[7.2]
  def change
    change_table :abandoned_checkouts, bulk: true do |t|
      t.integer :link_clicks, null: false, default: 0
      t.datetime :link_first_clicked_at
      t.datetime :link_last_clicked_at
    end
  end
end
