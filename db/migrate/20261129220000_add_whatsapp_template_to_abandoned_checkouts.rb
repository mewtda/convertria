# Qual modelo da Meta saiu em cada checkout da recuperação de carrinho: a tela de modelos mostra quantas
# mensagens o painel enviou por modelo, ao lado dos números da Meta (que chegam atrasados ou zerados).
# Os checkouts já avisados são casados pelo texto enviado (o corpo do modelo, com o nome no lugar do {{1}}).
class AddWhatsappTemplateToAbandonedCheckouts < ActiveRecord::Migration[7.2]
  def up
    add_reference :abandoned_checkouts, :whatsapp_template, null: true, foreign_key: { on_delete: :nullify }

    templates = select_rows('SELECT id, client_id, body FROM whatsapp_templates WHERE body IS NOT NULL')
                .map { |id, client_id, body| [id, client_id, template_regex(body)] }
    select_rows(<<~SQL.squish).each do |id, client_id, text|
      SELECT id, client_id, first_message_sent FROM abandoned_checkouts
      WHERE first_message_sent IS NOT NULL AND whatsapp_template_id IS NULL
    SQL
      match = templates.find { |_tid, tclient, regex| tclient.to_i == client_id.to_i && regex.match?(text) }
      execute("UPDATE abandoned_checkouts SET whatsapp_template_id = #{match[0].to_i} WHERE id = #{id.to_i}") if match
    end
  end

  def down
    remove_reference :abandoned_checkouts, :whatsapp_template, foreign_key: true
  end

  private

  def template_regex(body)
    parts = body.to_s.split('{{1}}', -1).map { |part| Regexp.escape(part) }
    /\A#{parts.join('.*?')}\z/m
  end
end
