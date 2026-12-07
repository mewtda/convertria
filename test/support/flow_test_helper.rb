# Registros mínimos para os testes de funis.
module FlowTestHelper
  def flow_client(attrs = {})
    Client.create!({ name: 'Loja Teste', email: "c-#{SecureRandom.hex(4)}@example.com" }.merge(attrs))
  end

  def flow_email_template(client, attrs = {})
    client.email_templates.create!({ name: 'Lembrete', subject: 'Oi {nome}', layout: 'image_top',
                                     blocks: EmailTemplate::BLANK[:blocks] }.merge(attrs))
  end

  def flow_whatsapp_template(client, attrs = {})
    client.whatsapp_templates.create!({ label: 'Carrinho', name: "carrinho_#{SecureRandom.hex(3)}",
                                        body: 'Olá, {{1}}', status: 'approved' }.merge(attrs))
  end

  # Aceita flow_definition({ s1: {...} }) e flow_definition('s1' => {...}) (vira keyword no Ruby 3).
  def flow_definition(steps = {}, start: nil, **inline)
    steps = steps.merge(inline).deep_stringify_keys
    { 'start' => (start || steps.keys.first).to_s, 'steps' => steps }
  end

  def flow_record(client, attrs = {})
    client.flows.create!({ name: 'Carrinho', trigger_type: 'checkout_abandoned',
                           definition: flow_definition('s1' => { type: 'delay', amount: 1, unit: 'days', next: nil }) }
                         .merge(attrs))
  end
end
