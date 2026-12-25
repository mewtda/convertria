module Ses
  # Aquecimento do domínio: o provedor desconfia de salto repentino de volume. Cada dia pode ir até o dobro
  # do dia mais cheio dos últimos 30, começando em 200. Vale só para campanhas.
  class WarmUp
    FIRST_DAY = 200
    GROWTH = 2
    HISTORY = 30

    def initialize(client)
      @client = client
    end

    def daily_limit
      @daily_limit ||= [FIRST_DAY, busiest_day * GROWTH].max
    end

    def limit_reached? = Billing::Usage.new(@client).today('email') >= daily_limit

    private

    def busiest_day
      today = Time.zone.today
      MessageUsage.where(client: @client, channel: 'email', day: (today - HISTORY)...today).maximum(:count).to_i
    end
  end
end
