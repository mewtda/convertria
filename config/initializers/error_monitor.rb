# frozen_string_literal: true

require "net/http"
require "json"

# Envia ao app mewtda-monitor TODOS os erros deste sistema, com cliente, usuário e tela ou job:
#   nao_tratado: derrubou a requisição ou o job
#   tratado:     o código fez rescue, mesmo sem registrar nada
#   log:         logger.warn/error chamado pelo app sem exceção
#   resposta:    a tela ou a API respondeu 4xx/5xx sem exceção, inclusive 401, 404 e endereço que não existe
#   externa:     Shopify, gateway, frete etc. respondeu 4xx/5xx a uma chamada nossa
#
# As exceções são anotadas na hora do raise e enviadas no fim da requisição ou do job, em outra thread.
# Nada daqui pode quebrar o sistema: sem MONITOR_URL e MONITOR_TOKEN fica desligado, e falha no envio só descarta.
module ErrorMonitor
  MAX_PER_SCOPE = 100
  QUEUE_SIZE = 1_000
  # Fluxo normal quando o código trata (data digitada errada, caractere fora do cupom, registro que já existe).
  # Se derrubar a requisição ou o job, ou se o app registrar no log, é enviado do mesmo jeito.
  IGNORED_CLASSES = %w[ActionController::RoutingError ActiveRecord::RecordNotFound ActiveRecord::Rollback
                       ActiveRecord::RecordNotUnique PG::UniqueViolation Date::Error EncodingError
                       StopIteration ClosedQueueError Puma::ConnectionError IO::WaitReadable IO::WaitWritable].freeze
  # Gems levantam e resolvem estes sozinhas (autoload, arquivo temporário do cache, conexão reaproveitada que fechou);
  # só interessam quando nascem no código do app.
  INTERNAL_CLASSES = [ NameError, TypeError, ArgumentError, Errno::ENOENT, EOFError ].freeze
  SECRETS = [
    [ /[\w.+-]+@[\w-]+\.[\w.-]+/, "[email]" ],
    [ /\b(?:shp[a-z]{2}_|sk_|pk_|rk_|EAA)[A-Za-z0-9_]+/, "[token]" ],
    [ /\b(bearer|basic)\s+[\w.~+\/=-]+/i, '\1 [token]' ],
    [ /((?:token|secret|password|senha|api_?key|signature|hmac)["']?\s*(?:=>|[=:])\s*["']?)[^\s"'&,}]+/i, '\1[filtrado]' ],
    [ /\b\d{3}\.?\d{3}\.?\d{3}-?\d{2}\b/, "[documento]" ]
  ].freeze

  Entry = Struct.new(:error, :owner, :kind, :forced)

  class Scope
    attr_reader :entries
    attr_accessor :source, :status

    def initialize(source)
      @source = source
      @entries = []
    end

    def add(error, owner: nil, kind: "tratado", forced: false)
      found = entries.find { |entry| entry.error.equal?(error) }
      unless found
        return if entries.size >= MAX_PER_SCOPE && !forced

        entries << (found = Entry.new(error, owner, kind, forced))
      end
      found.kind = kind if kind == "nao_tratado"
      found.forced ||= forced
    end
  end

  class << self
    attr_writer :transport

    def enabled? = !@transport.nil? || (ENV["MONITOR_URL"].to_s != "" && ENV["MONITOR_TOKEN"].to_s != "")

    def install!
      return if @installed

      @installed = true
      TracePoint.new(:raise) { |tp| on_raise(tp.raised_exception, tp.self) }.enable
      Rails.logger.extend(LoggerHook)
      Net::HTTP.prepend(HttpHook)
      ActiveSupport.on_load(:active_job) { around_perform { |job, block| ErrorMonitor.watch_job(job, &block) } }
      at_exit { drain(3) }
    end

    # Agrupa o que acontecer no bloco. Aninhado (job rodado dentro de uma requisição), cada um cuida do seu.
    def scoped(source)
      previous = Thread.current.thread_variable_get(:error_monitor_scope)
      scope = Scope.new(source)
      Thread.current.thread_variable_set(:error_monitor_scope, scope)
      yield scope
    ensure
      Thread.current.thread_variable_set(:error_monitor_scope, previous)
      flush(scope) if scope
    end

    def watch_job(job)
      scoped(job) do |scope|
        yield
      rescue StandardError => e
        scope.add(e, kind: "nao_tratado", forced: true)
        raise
      end
    end

    def on_raise(error, owner)
      return if Thread.current.thread_variable_get(:error_monitor_busy) || !error.is_a?(StandardError) || ignored?(error)

      if (scope = current_scope)
        scope.add(error, owner: owner)
      elsif from_app?(error)
        # Fora de requisição e job: rake do Scheduler, thread solta.
        flush(Scope.new(nil).tap { |solo| solo.add(error, owner: owner) })
      end
    rescue StandardError
      nil
    end

    def on_log(severity, message)
      return if Thread.current.thread_variable_get(:error_monitor_busy)

      stack = caller_locations(2, 20).to_a.reject { |line| line.path == __FILE__ || line.path.start_with?("<internal") }
      place = stack.map { |line| relative(line.to_s) }
      return unless place.first && app_line?(place.first)

      error = message.is_a?(Exception) ? message : $!
      if error.is_a?(StandardError)
        # Log dentro de um rescue: vale a exceção, que tem classe e origem.
        return current_scope.add(error, forced: true) if current_scope
        return unless ignored?(error)
      end

      deliver("log", severity, message.to_s, place, current_scope&.source, nil)
    rescue StandardError
      nil
    end

    # source: o controller ou, quando nenhuma rota atendeu, a própria requisição.
    def on_response(source, status)
      return if status < 400

      message = source.respond_to?(:response) ? response_message(source) : "Endereço que não existe"
      deliver("resposta", "HTTP #{status}", message, [], source, nil, status)
    rescue StandardError
      nil
    end

    # Só o host e o caminho: a query pode levar token.
    def on_external(host, method, path, status)
      return if status < 400 || Thread.current.thread_variable_get(:error_monitor_busy) || host.to_s.end_with?(".amazonaws.com")

      place = caller_locations(1, 80).to_a.map { |line| relative(line.to_s) }.select { |line| app_line?(line) }
      return if place.empty?

      deliver("externa", "HTTP #{status} de #{host}", "#{method} #{path.to_s.split("?").first}", place, current_scope&.source, nil, status)
    rescue StandardError
      nil
    end

    def current_scope = Thread.current.thread_variable_get(:error_monitor_scope)

    def drain(seconds)
      limit = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
      sleep 0.05 while @queue && (!@queue.empty? || @sending) && Process.clock_gettime(Process::CLOCK_MONOTONIC) < limit
    end

    # O que do escopo vai ser enviado. "raise Outro" dentro de um rescue: a causa vai na mensagem, não como erro à parte.
    def reportable(scope)
      causes = scope.entries.filter_map { |entry| entry.error.cause }
      scope.entries.select do |entry|
        next false if causes.any? { |cause| cause.equal?(entry.error) }

        entry.forced || (from_app?(entry.error) && !internal?(entry.error))
      end
    end

    private

    def flush(scope)
      return if scope.entries.empty?

      quietly do
        reportable(scope).each do |entry|
          error = entry.error
          message = error.message.to_s
          message += " (causa: #{error.cause.class}: #{error.cause.message})" if error.cause
          deliver(entry.kind, error.class.name.to_s, message, error.backtrace.to_a.map { |line| relative(line) }, scope.source, entry.owner, scope.status)
        end
      end
    end

    # Buscar o cliente pode usar o banco e falhar; isso não pode virar erro novo nem derrubar quem chamou.
    def quietly
      busy = Thread.current.thread_variable_get(:error_monitor_busy)
      Thread.current.thread_variable_set(:error_monitor_busy, true)
      yield
    rescue StandardError
      nil
    ensure
      Thread.current.thread_variable_set(:error_monitor_busy, busy)
    end

    def deliver(kind, error_class, message, backtrace, source, owner, status = nil)
      context = {}
      quietly { context = Context.build(source, owner) }
      context["status"] = status.to_s if status.to_i >= 400
      enqueue(kind: kind, error_class: error_class, message: clean(message), backtrace: backtrace.first(40), context: context)
    end

    def enqueue(payload)
      return @transport.call(payload) if @transport

      start_worker
      @queue.push(payload, true)
    rescue ThreadError
      nil # fila cheia
    end

    def start_worker
      return if @worker&.alive? && @pid == Process.pid

      (@lock ||= Mutex.new).synchronize do
        next if @worker&.alive? && @pid == Process.pid

        @pid = Process.pid
        @queue = SizedQueue.new(QUEUE_SIZE)
        @worker = Thread.new { work }
      end
    end

    def work
      Thread.current.thread_variable_set(:error_monitor_busy, true)
      while (payload = @queue.pop)
        @sending = true
        begin
          post(payload)
        rescue StandardError
          nil
        ensure
          @sending = false
        end
      end
    end

    def post(payload)
      uri = URI("#{ENV["MONITOR_URL"].chomp("/")}/api/errors")
      Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 3, read_timeout: 5) do |http|
        http.post(uri.path, JSON.generate(payload), "Content-Type" => "application/json", "Authorization" => "Bearer #{ENV["MONITOR_TOKEN"]}")
      end
    end

    def clean(text)
      SECRETS.reduce(text.to_s.scrub("")[0, 2_000]) { |result, (pattern, replacement)| result.gsub(pattern, replacement) }
    end

    def response_message(controller)
      body = controller.response.body.to_s
      unless controller.response.media_type.to_s.include?("json")
        return controller.respond_to?(:flash) ? controller.flash[:alert].to_s : ""
      end
      return "" if body.bytesize > 20_000

      data = JSON.parse(body)
      data = data["error"] || data["errors"] || data["message"] if data.is_a?(Hash)
      data = data["message"] || data if data.is_a?(Hash)
      data.is_a?(String) ? data : data.to_json
    rescue JSON::ParserError
      ""
    end

    # Roda a cada raise: o resultado fica guardado por classe.
    def ignored?(error)
      (@ignored ||= {}).fetch(error.class) do |klass|
        @ignored[klass] = klass.ancestors.any? { |ancestor| IGNORED_CLASSES.include?(ancestor.name) }
      end
    end

    def internal?(error)
      INTERNAL_CLASSES.any? { |klass| error.is_a?(klass) } && !app_line?(relative(error.backtrace.to_a.first.to_s))
    end

    def from_app?(error) = error.backtrace.to_a.any? { |line| app_line?(relative(line)) }
    def relative(line) = line.delete_prefix(@root ||= "#{Rails.root}/").sub(%r{\A.*/gems/}, "gems/")
    def app_line?(line) = line.start_with?("app/", "lib/")
  end

  # Quem é o cliente, o usuário e onde aconteceu.
  module Context
    module_function

    def build(source, owner)
      result = {}
      client = nil
      if source.respond_to?(:request) && source.respond_to?(:params)
        request = source.request
        user = user_of(source)
        result.merge!("local" => "#{source.class.name}##{source.action_name}", "requisicao" => "#{request.request_method} #{request.path}",
                      "host" => request.host, "request_id" => request.request_id)
        result["usuario"] = "#{user.try(:name).presence || user.try(:email)} (##{user.id})".strip if user
        client = from_controller(source, user)
      elsif source.is_a?(ActionDispatch::Request)
        result.merge!("local" => "Sem rota", "requisicao" => "#{source.request_method} #{source.path}", "host" => source.host,
                      "request_id" => source.request_id)
        client = from_request(source)
      elsif source.respond_to?(:arguments)
        result.merge!("local" => source.class.name, "job_id" => source.job_id, "tentativa" => source.executions.to_s)
        client = from_job(source)
      else
        result["local"] = File.basename($PROGRAM_NAME)
      end
      # Job que percorre várias lojas: o objeto que levantou o erro sabe de qual loja era.
      client = client_of(owner) || from_ivars(owner) || client
      result.merge!("cliente_id" => client.id.to_s, "cliente" => client.name.to_s) if client
      result
    end

    # Só o usuário já carregado. Chamar current_user aqui faria o Devise autenticar com os dados do formulário,
    # pulando a verificação em 2 etapas.
    def user_of(controller) = controller.instance_variable_get(:@current_user)

    def from_controller(controller, user)
      from_ivars(controller) || find(controller.params[:client_id]) || from_request(controller.request) ||
        (find(controller.session[:selected_client_id] || controller.session[:client_id]) if controller.respond_to?(:session)) || client_of(user)
    end

    # Domínio próprio da loja ou o ?shop= que a Shopify manda.
    def from_request(request)
      columns = ::Client.column_names
      shop = request.query_parameters["shop"].presence
      found = ::Client.find_by(custom_domain: request.host) if columns.include?("custom_domain")
      found || (%w[shopify_shop_url shop_domain] & columns).lazy.filter_map { |column| ::Client.find_by(column => shop) if shop }.first
    end

    def from_job(job)
      names = job.method(:perform).parameters.map(&:last)
      args = job.arguments.flat_map { |arg| arg.is_a?(Hash) ? arg.to_a : [ [ nil, arg ] ] }
      args.each_with_index do |(key, value), index|
        found = client_of(value) || by_name(job, (key || names[index]).to_s, value)
        return found if found
      end
      nil
    end

    # order_id: 10 vira Order.find_by(id: 10).client
    def by_name(job, name, value)
      return find(value) if name == "client_id"
      return unless name.end_with?("_id") && value

      base = name.delete_suffix("_id").classify
      model = [ "#{job.class.name.deconstantize}::#{base}", base ].filter_map { |path| path.delete_prefix("::").safe_constantize }.first
      client_of(model.find_by(id: value)) if model.respond_to?(:find_by)
    end

    def from_ivars(object)
      return if object.nil? || object.is_a?(Module)

      names = object.instance_variables.reject { |name| name.start_with?("@_") }
      names = (%i[@client @current_client] & names) | names
      names.each do |name|
        value = object.instance_variable_get(name)
        found = name == :@client_id ? find(value) : (client_of(value) unless value.is_a?(::User))
        return found if found
      end
      nil
    end

    def client_of(object)
      return unless object.is_a?(ActiveRecord::Base)
      return object if object.is_a?(::Client)
      return object.client if object.class.reflect_on_association(:client)

      object.class.reflect_on_all_associations(:belongs_to).each do |association|
        next if association.polymorphic? || !association.klass.reflect_on_association(:client)

        found = object.public_send(association.name)&.client
        return found if found
      end
      nil
    end

    def find(id) = id.present? ? ::Client.find_by(id: id) : nil
  end

  module LoggerHook
    def warn(message = nil, &block) = super.tap { ErrorMonitor.on_log("Aviso no log", message || block&.call) }
    def error(message = nil, &block) = super.tap { ErrorMonitor.on_log("Erro no log", message || block&.call) }
  end

  module HttpHook
    def request(req, body = nil, &block)
      return super unless started?

      super.tap { |response| ErrorMonitor.on_external(address, req.method, req.path, response.code.to_i) }
    end
  end

  # Fica por dentro do tratamento de erros do Rails: aqui a exceção ainda está passando.
  class Middleware
    def initialize(app)
      @app = app
    end

    def call(env)
      ErrorMonitor.scoped(nil) do |scope|
        response = @app.call(env)
        controller = env["action_controller.instance"]
        scope.source = controller
        scope.status = response.first
        if response.first >= 400 && ErrorMonitor.reportable(scope).empty?
          ErrorMonitor.on_response(controller || ActionDispatch::Request.new(env), response.first)
        end
        response
      rescue StandardError => e
        scope.source = env["action_controller.instance"]
        status = ActionDispatch::ExceptionWrapper.status_code_for_exception(e.class.name)
        scope.status = status
        scope.add(e, kind: status >= 500 ? "nao_tratado" : "tratado", forced: true)
        raise
      end
    end
  end
end

Rails.application.config.middleware.use ErrorMonitor::Middleware if ErrorMonitor.enabled?
Rails.application.config.after_initialize { ErrorMonitor.install! if ErrorMonitor.enabled? }
