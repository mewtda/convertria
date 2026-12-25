module Ses
  # Freio automático: a conta da AWS é uma só para todas as lojas, então quem passa do limite de endereços
  # inexistentes ou de denúncias de spam para de fazer marketing até a taxa dos últimos 7 dias baixar.
  # Os limites são os que o Gmail (0,3% de spam) e a AWS (5% de bounce) usam para punir o remetente.
  class Reputation
    WINDOW = 7.days
    MIN_MESSAGES = 50
    MAX_BOUNCE_RATE = 0.05
    MAX_COMPLAINT_RATE = 0.003
    MIN_COMPLAINTS = 2

    def initialize(client)
      @client = client
    end

    # Motivo para não enviar marketing agora, ou nil.
    def pause_reason
      delivered = count('delivery')
      bounced = events.where(event_type: 'bounce', bounce_type: 'permanent').distinct.count(:ses_message_id)
      total = delivered + bounced
      return if total < MIN_MESSAGES
      return note('muitos endereços da lista não existem', bounced, total) if bounced >= total * MAX_BOUNCE_RATE

      complaints = count('complaint')
      note('muita gente marcou como spam', complaints, total) if complaints >= MIN_COMPLAINTS && complaints >= total * MAX_COMPLAINT_RATE
    end

    private

    def events = EmailEvent.where(client_id: @client.id, occurred_at: WINDOW.ago..)
    def count(type) = events.where(event_type: type).distinct.count(:ses_message_id)

    def note(reason, amount, total)
      "Pausado para proteger a entrega: #{reason} (#{amount} de #{total} em 7 dias). Volta sozinho quando a taxa baixar."
    end
  end
end
