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
    ErrorMonitor.instance_variable_set(:@coded, nil)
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

  test "arquivo temporário que uma gem procura e não acha não conta, mas o do app conta" do
    ErrorMonitor.scoped(nil) { FileUtils.touch("/nao/existe/cache") rescue nil }
    assert_empty @sent

    ErrorMonitor.scoped(nil) { File.read("/nao/existe") rescue nil }
    assert_equal [ "Errno::ENOENT" ], @sent.pluck(:error_class)
  end

  test "nunca chama current_user, que no Devise autenticaria com o formulário" do
    controller = Object.new
    def controller.current_user = raise("não pode chamar")

    assert_nil ErrorMonitor::Context.user_of(controller)
  end

  test "toda resposta 4xx e 5xx é enviada, inclusive 401, 404 e endereço sem rota" do
    [ 400, 401, 404, 422, 500 ].each do |status|
      ErrorMonitor::Middleware.new(->(_env) { [ status, {}, [] ] }).call(Rack::MockRequest.env_for("/nao-existe?token=abc"))
    end
    ErrorMonitor::Middleware.new(->(_env) { [ 200, {}, [] ] }).call(Rack::MockRequest.env_for("/"))

    assert_equal %w[400 401 404 422 500], @sent.map { |payload| payload[:context]["status"] }
    assert_equal "GET /nao-existe", @sent.first[:context]["requisicao"]
  end

  test "leva o site que chamou, só o endereço, sem o caminho nem a query" do
    app = ErrorMonitor::Middleware.new(->(_env) { [ 404, {}, [] ] })
    app.call(Rack::MockRequest.env_for("/widget", "HTTP_ORIGIN" => "https://loja.com"))
    app.call(Rack::MockRequest.env_for("/widget", "HTTP_REFERER" => "https://outra.com/conta?token=abc"))
    app.call(Rack::MockRequest.env_for("/widget", "HTTP_REFERER" => "isto não é endereço"))

    assert_equal [ "loja.com", "outra.com", nil ], @sent.map { |payload| payload[:context]["origem"] }
  end

  test "erro relançado fora de requisição e job (rake do Scheduler) conta uma vez" do
    integration = Integration.new(nil)
    2.times do
      begin
        integration.fail!
      rescue IOError => e
        raise e # como a transação do Active Record faz
      end
    rescue IOError
      nil
    end

    assert_equal 2, @sent.size
  end

  test "registro não encontrado que vira 404 é enviado" do
    app = ErrorMonitor::Middleware.new(->(_env) { raise ActiveRecord::RecordNotFound, "sem pedido" })
    assert_raises(ActiveRecord::RecordNotFound) { app.call(Rack::MockRequest.env_for("/pedidos/1")) }

    assert_equal [ [ "tratado", "404" ] ], @sent.map { |payload| [ payload[:kind], payload[:context]["status"] ] }
  end

  test "chamada externa com erro é enviada sem a query" do
    ErrorMonitor.on_external("loja.myshopify.com", "GET", "/admin/orders.json?access_token=x", 404)
    ErrorMonitor.on_external("loja.myshopify.com", "GET", "/admin/orders.json", 200)

    assert_equal [ [ "externa", "HTTP 404 de loja.myshopify.com", "GET /admin/orders.json" ] ],
                 @sent.map { |payload| payload.values_at(:kind, :error_class, :message) }
  end

  test "lista vazia da Nuvemshop, que vem como 404, não é erro" do
    ErrorMonitor.on_external("api.nuvemshop.com.br", "GET", "/2025-03/1/orders", 404, '{"code":404,"description":"Last page is 0"}')
    ErrorMonitor.on_external("api.nuvemshop.com.br", "GET", "/2025-03/1/orders/9", 404, '{"code":404,"description":"Order not found"}')

    assert_equal [ "GET /2025-03/1/orders/9" ], @sent.pluck(:message)
  end

  test "mostra o usuário logado, pelo nome ou pelo e-mail" do
    names = [ "Bia", nil ].map do |name|
      controller = ActionController::Base.new
      controller.request = ActionDispatch::TestRequest.create
      controller.params = {}
      controller.instance_variable_set(:@current_user, Struct.new(:id, :name, :email).new(12, name, "bia@loja.com"))
      ErrorMonitor::Context.build(controller, nil)["usuario"]
    end

    assert_equal [ "Bia (#12)", "bia@loja.com (#12)" ], names
  end

  test "manda o trecho do código na primeira vez e não repete" do
    2.times { ErrorMonitor.scoped(nil) { Integration.new(nil).fail! rescue nil } }

    code = @sent.first[:codigo].first
    assert_equal "test/initializers/error_monitor_test.rb", code[:arquivo]
    assert_match(/^\d+: .*raise\(IOError/, code[:trecho])
    assert_empty @sent.last[:codigo]
  end

  test "lê o uso do banco" do
    usage = ErrorMonitor.database_usage

    assert_operator usage["bytes"], :>, 0
    assert_operator usage["connections"], :>=, 1
    assert_not_nil usage["active_ms"]
    assert_not_empty usage["tables"]
    assert_kind_of Array, usage["queries"]
  end

  test "problema no envio não aparece para quem chamou" do
    ErrorMonitor.transport = ->(_payload) { raise "monitor fora" }

    assert_equal :ok, ErrorMonitor.scoped(nil) { (raise IOError, "x" rescue nil); :ok }
  end
end
