# Recuperação de carrinho mais parecida com a das grandes lojas:
# - botão "Copiar código" dos modelos da Meta: guarda a posição dele (e a do botão de link, que deixa de ser
#   sempre o primeiro) para o envio preencher o cupom da automação;
# - domínio de links da loja (ex.: link.fernandafarah.com.br, um CNAME para o painel): o botão
#   "Finalizar compra" passa a mostrar o domínio da loja no lugar de www.mewtda.com.br.
class AddCopyCodeAndCartLinkDomain < ActiveRecord::Migration[7.2]
  def change
    change_table :whatsapp_templates, bulk: true do |t|
      t.integer :url_button_index
      t.integer :copy_code_button_index
    end

    add_column :clients, :cart_link_domain, :string
    add_index :clients, :cart_link_domain, unique: true
  end
end
