require 'test_helper'

# Uma rodada por hora dispara um job por loja Nuvemshop, na fila "sync", que roda várias lojas ao
# mesmo tempo (capsule do Sidekiq). A mesma loja nunca sincroniza duas vezes ao mesmo tempo.
class Nuvemshop::SyncJobTest < ActiveJob::TestCase
  def nuvemshop_client(name)
    Client.create!(name:, email: "#{name.downcase}-#{SecureRandom.hex(3)}@example.com", active: true,
                   nuvemshop_store_id: rand(1_000_000), nuvemshop_access_token: 'tok',
                   nuvemshop_store_url: "#{name.downcase}.lojavirtualnuvem.com.br")
  end

  # Outra rodada da mesma loja em andamento: uma conexão separada (os testes dividem a mesma) segura a trava.
  def hold_store_lock(client_id, held, release)
    conn = ActiveRecord::Base.connection_pool.send(:new_connection)
    conn.select_value("SELECT pg_advisory_lock(#{Nuvemshop::SyncJob::LOCK_CLASS}, #{client_id})")
    held << true
    release.pop
    conn.select_value("SELECT pg_advisory_unlock(#{Nuvemshop::SyncJob::LOCK_CLASS}, #{client_id})")
  ensure
    conn&.disconnect!
  end

  test 'the hourly run queues one job per connected store in the sync queue' do
    a = nuvemshop_client('Aylla')
    b = nuvemshop_client('Outra')
    Client.create!(name: 'Shopify', email: "s-#{SecureRandom.hex(3)}@example.com", active: true)

    assert_enqueued_jobs 2, only: Nuvemshop::SyncJob, queue: 'sync' do
      Nuvemshop::RecentSyncJob.perform_now
    end
    queued = enqueued_jobs.select { |j| j[:job] == Nuvemshop::SyncJob }.map { |j| j[:args].first }
    assert_equal [a.id, b.id].sort, queued.sort
  end

  test 'a store that is already syncing is skipped instead of running twice' do
    client = nuvemshop_client('Aylla')
    calls = 0
    fake = Object.new
    fake.define_singleton_method(:run) { |**| calls += 1; {} }

    Nuvemshop::Sync.stub(:new, fake) do
      # Outra rodada da mesma loja em andamento (outra conexão segura a trava da loja).
      held = Queue.new
      release = Queue.new
      other = Thread.new do
        hold_store_lock(client.id, held, release)
      end
      held.pop
      Nuvemshop::SyncJob.perform_now(client.id)
      release << true
      other.join
      assert_equal 0, calls, 'com a trava da loja tomada, a segunda rodada não sincroniza'

      Nuvemshop::SyncJob.perform_now(client.id)
      assert_equal 1, calls
    end
  end

  test 'the first full sync of a store tries again later instead of being lost' do
    client = nuvemshop_client('Aylla')
    held = Queue.new
    release = Queue.new
    other = Thread.new do
      hold_store_lock(client.id, held, release)
    end
    held.pop

    assert_enqueued_with(job: Nuvemshop::SyncJob, args: [client.id, { full: true, webhook_url: 'https://x/webhooks' }]) do
      Nuvemshop::SyncJob.perform_now(client.id, full: true, webhook_url: 'https://x/webhooks')
    end
  ensure
    release << true
    other&.join
  end
end
