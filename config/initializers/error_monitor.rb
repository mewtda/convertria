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
# O erro leva junto o trecho do código por onde passou, para o monitor sugerir a correção. A cada 5 minutos vai também
# o uso do banco: tamanho, conexões, processamento, maiores tabelas e consultas mais pesadas.
#
# As exceções são anotadas na hora do raise e enviadas no fim da requisição ou do job, em outra thread.
# Nada daqui pode quebrar o sistema: sem MONITOR_URL e MONITOR_TOKEN fica desligado, e falha no envio só descarta.
module ErrorMonitor
  MAX_PER_SCOPE = 100
  QUEUE_SIZE = 1_000
  DATABASE_EVERY = 300
  CODE_FILES = 4
  CODE_KEYS = 500
  DATABASE_SQL = <<~SQL
    SELECT pg_database_size(datname) AS bytes, active_time::bigint AS active_ms, xact_commit + xact_rollback AS transactions,
           blks_hit, blks_read, temp_bytes, deadlocks, current_setting('max_connections')::int AS max_connections,
           (SELECT rolconnlimit FROM pg_roles WHERE rolname = current_user) AS role_limit,
           (SELECT count(*) FROM pg_stat_activity WHERE usename = current_user) AS connections
    FROM pg_stat_database WHERE datname = current_database()
  SQL
  TABLES_SQL = <<~SQL
    SELECT relname AS name, pg_total_relation_size(oid) AS bytes, greatest(reltuples, 0)::bigint AS rows
    FROM pg_class WHERE relkind IN ('r', 'm') AND relnamespace = 'public'::regnamespace ORDER BY 2 DESC LIMIT 8
  SQL
  # O Postgres já guarda as consultas sem os valores ($1, $2).
  QUERIES_SQL = <<~SQL
    SELECT left(regexp_replace(query, '\\s+', ' ', 'g'), 400) AS query, calls, round(total_exec_time)::bigint AS total_ms
    FROM pg_stat_statements
    WHERE dbid = (SELECT oid FROM pg_database WHERE datname = current_database())
      AND userid = (SELECT oid FROM pg_roles WHERE rolname = current_user) AND query NOT ILIKE '%pg\\_%'
    ORDER BY total_exec_time DESC LIMIT 8
  SQL
  # Fluxo normal quando o código trata (data digitada errada, caractere fora do cupom, registro que já existe).
  # Se derrubar a requisição ou o job, ou se o app registrar no log, é enviado do mesmo jeito.
  IGNORED_CLASSES = %w[ActionController::RoutingError ActiveRecord::RecordNotFound ActiveRecord::Rollback
                       ActiveRecord::RecordNotUnique PG::UniqueViolation Date::Error EncodingError
                       StopIteration ClosedQueueError Puma::ConnectionError IO::WaitReadable IO::WaitWritable].freeze
  # Gems levantam e resolvem estes sozinhas (autoload, arquivo temporário do cache, conexão reaproveitada que fechou);
  # só interessam quando nascem no código do app.
  INTERNAL_CLASSES = [ NameError, TypeError, ArgumentError, Errno::ENOENT, EOFError ].freeze
  # 404 que faz parte da API: a Nuvemshop responde assim quando a lista está vazia.
  EXPECTED_404 = { "api.nuvemshop.com.br" => "Last page" }.freeze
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
      sample_database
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
        # Fora de requisição e job: rake do Scheduler, thread solta. Relançar (transação, ensure) passa aqui de novo com o mesmo erro.
        return if Thread.current.thread_variable_get(:error_monitor_last).equal?(error)

        Thread.current.thread_variable_set(:error_monitor_last, error)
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
    def on_external(host, method, path, status, body = nil)
      return if status < 400 || Thread.current.thread_variable_get(:error_monitor_busy) || host.to_s.end_with?(".amazonaws.com")

      return if status == 404 && EXPECTED_404.key?(host) && body.to_s.include?(EXPECTED_404[host])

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

    # Tamanho e contadores acumulados do Postgres; o monitor calcula a diferença entre uma leitura e a outra.
    def database_usage
      ActiveRecord::Base.connection_pool.with_connection do |connection|
        usage = connection.select_one(DATABASE_SQL)
        usage["tables"] = connection.select_all(TABLES_SQL).to_a
        usage["queries"] = heavy_queries(connection)
        usage
      end
    end

    private

    # Sem a extensão pg_stat_statements o resto continua valendo.
    def heavy_queries(connection)
      connection.select_all(QUERIES_SQL).to_a
    rescue ActiveRecord::StatementInvalid
      []
    end

    def sample_database
      return if !@installed || @transport

      now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      return if @sampled_at && now - @sampled_at < DATABASE_EVERY

      @sampled_at = now
      enqueue(:database)
    rescue StandardError
      nil
    end

    # Só na primeira vez de cada erro neste processo: repetição não precisa mandar o código de novo.
    def code_for(kind, error_class, backtrace, source)
      frames = backtrace.select { |line| app_line?(line) }
      key = [ kind, error_class, frames.first || source.class.name, (source.action_name if source.respond_to?(:action_name)) ]
      @coded ||= {}
      return [] if @coded.key?(key) || @coded.size >= CODE_KEYS

      @coded[key] = true
      places = frames.filter_map { |line| line.match(/\A(.+?):(\d+)/)&.captures }.map { |path, number| [ path, number.to_i - 25, number.to_i + 15 ] }
      places = [ action_place(source) ].compact if places.empty?
      places.uniq(&:first).first(CODE_FILES).filter_map { |path, from, to| excerpt(path, from, to) }
    rescue StandardError
      []
    end

    # Resposta 4xx/5xx sem exceção: o que interessa é a action que respondeu.
    def action_place(controller)
      return unless controller.respond_to?(:action_name) && controller.respond_to?(controller.action_name.to_s)

      path, line = controller.method(controller.action_name).source_location
      [ relative(path), line - 3, line + 45 ] if path && app_line?(relative(path))
    end

    def excerpt(path, from, to)
      from = [ from, 1 ].max
      lines = File.foreach(Rails.root.join(path)).with_index(1).select { |_text, number| number.between?(from, to) }
      return if lines.empty?

      text = lines.map { |line, number| "#{number}: #{line.chomp.scrub("")[0, 200]}" }.join("\n")
      { arquivo: path, trecho: text.gsub(*SECRETS[1]) }
    rescue SystemCallError
      nil
    end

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
      enqueue(kind: kind, error_class: error_class, message: clean(message), backtrace: backtrace.first(40), context: context,
              codigo: code_for(kind, error_class, backtrace, source))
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
          payload == :database ? post("/api/database", database_usage) : post("/api/errors", payload)
        rescue StandardError
          nil
        ensure
          @sending = false
        end
      end
    end

    def post(path, payload)
      uri = URI("#{ENV["MONITOR_URL"].chomp("/")}#{path}")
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
      origin = origin_of(source.is_a?(ActionDispatch::Request) ? source : source.try(:request))
      result["origem"] = origin if origin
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

    # Site que chamou (widgets rodam na loja). Só o endereço: o caminho e a query podem levar dados.
    def origin_of(request)
      return unless request.is_a?(ActionDispatch::Request)

      URI.parse(request.headers["Origin"].presence || request.referer.to_s).host&.first(200)
    rescue URI::InvalidURIError
      nil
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

      super.tap do |response|
        status = response.code.to_i
        body = response.body if status == 404 && EXPECTED_404.key?(address)
        ErrorMonitor.on_external(address, req.method, req.path, status, body)
      end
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
