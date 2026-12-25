require 'sidekiq/api'

# Saúde do sistema para o mewtda-monitor: 200 com tudo certo, 503 dizendo o que falhou.
class HealthCheck
  def self.call(_env)
    checks = new.checks
    ok = checks.values.all?
    [ ok ? 200 : 503, { "content-type" => "application/json", "cache-control" => "no-store" },
      [ { status: ok ? "ok" : "fail", checks: checks }.to_json ] ]
  end

  def checks = { database: database?, redis: redis?, worker: worker? }

  private

  def database? = attempt { ActiveRecord::Base.connection_pool.with_connection { |db| db.select_value("SELECT 1") == 1 } }
  def redis? = attempt { Sidekiq.redis { |redis| redis.call('PING') } == 'PONG' }
  # O worker se anuncia no Redis a cada poucos segundos; sem ele, campanhas e sincronizações param.
  def worker? = attempt { Sidekiq::ProcessSet.new.size.positive? }

  def attempt
    yield
  rescue StandardError
    false
  end
end
