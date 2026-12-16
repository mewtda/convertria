module Webhooks
  # Aviso do Tiny de que a situação de pedidos de uma empresa mudou (um endereço por empresa, com o id assinado dela).
  # O aviso só diz quais pedidos olhar: o job relê cada um no Tiny antes de gerar qualquer coisa.
  class TinyController < ActionController::API
    MAX_BYTES = 512.kilobytes

    def create
      account = TinyAccount.find_signed(params[:token].to_s, purpose: :tiny_webhook)
      return head :not_found unless account

      raw = request.body.read(MAX_BYTES + 1).to_s
      return head :payload_too_large if raw.bytesize > MAX_BYTES

      CustomAutomations::BranchOrderWebhookJob.perform_later(account.id, order_ids(raw))
      head :ok
    end

    private

    # O formato do aviso muda conforme a versão do Tiny: aceita { dados: { id } }, { pedidos: [{ id }] } e { id }, em JSON
    # ou formulário.
    def order_ids(raw)
      data = parse(raw) || request.request_parameters
      data = data.merge('dados' => parse(data['dados'])) if data.is_a?(Hash) && data['dados'].is_a?(String)
      return [] unless data.is_a?(Hash)

      orders = Array(data['pedidos']).grep(Hash).map { |p| p['id'] || p.dig('pedido', 'id') }
      dados = data['dados'].is_a?(Hash) ? data['dados'] : {}
      candidates = [data['id'], dados['id'], dados['idPedido'], *orders]
      candidates.map(&:to_s).grep(/\A\d+\z/).uniq.first(50)
    end

    def parse(text)
      JSON.parse(text)
    rescue JSON::ParserError, TypeError
      nil
    end
  end
end
