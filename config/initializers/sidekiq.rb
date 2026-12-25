# O Heroku Redis usa TLS (rediss://) com certificado autoassinado: sem isso o
# Sidekiq recusa a conexão e nenhum job entra na fila. A conexão continua
# criptografada; só a verificação do certificado do Redis é dispensada
# (recomendação do Heroku para o Heroku Redis).
def sidekiq_redis_config(url = ENV['REDIS_URL'])
  config = { url: url }
  config[:ssl_params] = { verify_mode: OpenSSL::SSL::VERIFY_NONE } if url.to_s.start_with?('rediss://')
  config
end

Sidekiq.configure_server do |config|
  config.redis = sidekiq_redis_config
  # Sincronizações das lojas (um job por loja, disparados juntos pela rodada da hora): fila própria,
  # várias ao mesmo tempo. A fila default continua com 1 por vez (campanhas, WhatsApp, automações).
  config.capsule('sync') do |capsule|
    capsule.concurrency = ENV.fetch('SIDEKIQ_SYNC_CONCURRENCY', 5).to_i
    capsule.queues = %w[sync]
  end
end
Sidekiq.configure_client { |config| config.redis = sidekiq_redis_config }

schedule_file = Rails.root.join('config', 'schedule.yml')

# Crons que saíram do schedule.yml: load_from_hash não apaga entradas antigas do Redis.
# whatsapp_recovery era da Evolution, removida do painel.
REMOVED_CRON_JOBS = %w[whatsapp_recovery].freeze

if Sidekiq.server? && File.exist?(schedule_file)
  Rails.application.config.after_initialize do
    jobs = YAML.load_file(schedule_file)
    active = BuscaFrete.active_schedule(jobs)
    (REMOVED_CRON_JOBS + (jobs.keys - active.keys)).each { |name| Sidekiq::Cron::Job.destroy(name) }
    Sidekiq::Cron::Job.load_from_hash(active)
  end
end
