module Webhooks
  # Aviso do Tiny de que pedidos de uma empresa mudaram (um endereço por empresa, com o id assinado dela). O conteúdo do
  # aviso não é usado: ele só adianta a rotina dos pedidos da Belvedere, que relê tudo no Tiny e na Shopify.
  class TinyController < ActionController::API
    PURPOSE = :tiny_webhook
    # Vários avisos seguidos viram uma rodada só; a espera deixa o pedido terminar de entrar no Tiny.
    WAIT = 1.minute

    def create
      account = TinyAccount.find_signed(params[:token].to_s, purpose: PURPOSE)
      return head :not_found unless account

      kind = CustomAutomations::StoreOrder::KIND
      if account.cnpj == CustomAutomations::StoreOrder::SOURCE_CNPJ && CustomAutomations::Registry.routines_for(account.client).key?(kind) &&
         Rails.cache.write("tiny_webhook/#{account.id}", true, unless_exist: true, expires_in: WAIT)
        CustomAutomations::RoutineJob.set(wait: WAIT).perform_later(kind, account.client_id)
      end
      head :ok
    end
  end
end
