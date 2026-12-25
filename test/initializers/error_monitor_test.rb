require "test_helper"

class ErrorMonitorTest < ActiveSupport::TestCase
  class Integration
    def initialize(client) = @client = client
    def fail! = raise(IOError, "Shopify fora do ar para ana@loja.com token=abc123")
  end

  class SwallowJob < ActiveJob::Base
    def perform(outcome)
      raise KeyError, "deu ruim"
    rescue KeyError
      raise if outcome == "explode"
    end
  end

  setup do
    @sent = []
    ErrorMonitor.transport = ->(payload) { @sent << payload }
    # Os erros nascem neste arquivo; para o cliente, ele faz as vezes de app/.
    ErrorMonitor.singleton_class.alias_method(:original_app_line?, :app_line?)
    ErrorMonitor.define_singleton_method(:app_line?) { |line| line.include?("error_monitor_test.rb") }
    @tracer = TracePoint.new(:raise) { |tp| ErrorMonitor.on_raise(tp.raised_exception, tp.self) }
    @tracer.enable
  end

  teardown do
    @tracer.disable
    ErrorMonitor.singleton_class.remove_method(:app_line?)
    ErrorMonitor.singleton_class.alias_method(:app_line?, :original_app_line?)
    ErrorMonitor.singleton_class.remove_method(:original_app_line?)
    ErrorMonitor.transport = nil
  end

  test "erro engolido pelo código sai com o cliente e sem dados sensíveis" do
    ErrorMonitor.scoped(nil) { Integration.new(Client.new(id: 7, name: "Loja Sete")).fail! rescue nil }

    assert_equal [ "tratado" ], @sent.pluck(:kind)
    assert_equal({ "cliente_id" => "7", "cliente" => "Loja Sete" }, @sent.first[:context].slice("cliente_id", "cliente"))
    assert_equal "Shopify fora do ar para [email] token=[filtrado]", @sent.first[:message]
  end

  test "diferencia o que derrubou o job do que foi tratado, sem repetir" do
    job = SwallowJob.new("explode")
    assert_raises(KeyError) { ErrorMonitor.watch_job(job) { job.perform("explode") } }
    ErrorMonitor.watch_job(job) { job.perform("ok") }

    assert_equal %w[nao_tratado tratado], @sent.pluck(:kind)
    assert_equal "ErrorMonitorTest::SwallowJob", @sent.first[:context]["local"]
  end

  test "exceção trocada por outra vira um erro só, com a causa" do
    ErrorMonitor.scoped(nil) do
      begin
        raise IOError, "origem"
      rescue IOError
        raise "final"
      end
    rescue RuntimeError
      nil
    end

    assert_equal [ "final (causa: IOError: origem)" ], @sent.pluck(:message)
  end

  test "data inválida tratada não conta como erro" do
    ErrorMonitor.scoped(nil) { Date.parse("xx") rescue nil }

    assert_empty @sent
  end

  test "nunca chama current_user, que no Devise autenticaria com o formulário" do
    controller = Object.new
    def controller.current_user = raise("não pode chamar")

    assert_nil ErrorMonitor::Context.user_of(controller)
  end

  test "problema no envio não aparece para quem chamou" do
    ErrorMonitor.transport = ->(_payload) { raise "monitor fora" }

    assert_equal :ok, ErrorMonitor.scoped(nil) { (raise IOError, "x" rescue nil); :ok }
  end
end
