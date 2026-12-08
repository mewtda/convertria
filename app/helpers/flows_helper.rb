module FlowsHelper
  STEP_NAMES = { 'email' => 'E-mail', 'whatsapp' => 'WhatsApp', 'split' => 'Divisão', 'trigger_split' => 'Divisão pelo carrinho' }.freeze

  # Onde a pessoa está no funil, em palavras (página e painel "Pessoas" do editor).
  def self.step_label(definition, id)
    return 'Fim' if id.nil?

    step = definition.step(id)
    return 'Passo removido' unless step
    return "Esperando #{step['amount']} #{Flows::Definition::UNITS[step['unit']]}(s)" if step['type'] == 'delay'

    STEP_NAMES.fetch(step['type'], step['type'])
  end

  def flow_step_label(definition, id) = FlowsHelper.step_label(definition, id)
end
