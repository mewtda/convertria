module CustomAutomations
  # Situação da sincronização de estoque para a tela. A porcentagem é uma estimativa pela duração da última rodada e
  # para em 99% até a rodada terminar de verdade.
  class StockSyncProgress
    DEFAULT_SECONDS = 240
    # Pedido que o worker não começou nesse tempo deixa de aparecer como "na fila".
    QUEUE_TTL = 10.minutes

    def initialize(setting, now: Time.current)
      @settings = setting&.settings || {}
      @now = now
    end

    # Marca o clique em "Rodar agora" direto no banco, sem regravar o estado que a rodada usa.
    def self.queued!(client)
      setting = CustomAutomationSetting.for(client, TinyStockSync::KIND)
      setting.save! if setting.new_record?
      CustomAutomationSetting.where(id: setting.id)
                             .update_all(['settings = jsonb_set(settings, ?, to_jsonb(?::text))', '{queued_at}', Time.current.iso8601])
    end

    def to_h
      { state:, active: state != 'idle', percent:, elapsed:, expected:, expected_label: duration(expected), label:, detail:,
        finished: @settings['last_error'].blank? }
    end

    private

    def running_since = time('running_since')

    def state
      return 'running' if running_since && running_since > @now - TinyStockSync::LOCK_TTL

      queued = time('queued_at')
      queued && queued > @now - QUEUE_TTL ? 'queued' : 'idle'
    end

    def elapsed = state == 'running' ? (@now - (time('started_at') || running_since)).to_i.clamp(0, 86_400) : 0
    def expected = [@settings['last_duration'].to_i, 0].max.then { |s| s.zero? ? DEFAULT_SECONDS : s }
    def percent = [elapsed * 100 / expected, 99].min

    def label
      return 'Sincronizando agora' if state == 'running'
      return 'Na fila para começar' if state == 'queued'

      running_since ? 'A última sincronização foi interrompida' : 'Nenhuma sincronização rodando'
    end

    def detail
      last = @settings['last_duration'].to_i
      last.positive? ? "A última levou #{duration(last)}." : ''
    end

    def duration(seconds) = seconds < 60 ? "#{seconds} s" : "#{seconds / 60} min #{seconds % 60} s"
    def time(key) = @settings[key].presence && Time.zone.parse(@settings[key])
  end
end
