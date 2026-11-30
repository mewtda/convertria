# Chat do WhatsApp (API Oficial): caixa de entrada por abas, conversa com respostas da equipe, notas internas,
# anexos, respostas rápidas e modelos aprovados (fora da janela de 24h da Meta), e o painel do cliente da loja.
# A página atualiza sozinha (poll a cada poucos segundos) com conversas e mensagens novas.
class ChatsController < ApplicationController
  include ClientScoped

  TABS = { 'waiting' => 'Aguardando', 'mine' => 'Minhas', 'team' => 'Equipe', 'closed' => 'Concluídas' }.freeze
  MAX_UPLOAD = 16.megabytes

  # Em breve: por enquanto só administradores (para testar e gravar a análise do app na Meta).
  before_action :require_admin_while_soon
  before_action :set_client
  before_action :require_client!
  before_action :set_chat, except: %i[index poll start]

  def index
    @tab = TABS.key?(params[:tab]) ? params[:tab] : 'waiting'
    @chats = list_scope.limit(80)
    @counts = TABS.keys.index_with { |tab| WhatsappChat.for_tab(tab, current_user).where(client: @client).count }
    @chat = @client.whatsapp_chats.find_by(id: params[:id])
    load_chat_details if @chat
  end

  # Atualização automática: lista da aba e mensagens novas da conversa aberta (depois do id `after`).
  def poll
    @tab = TABS.key?(params[:tab]) ? params[:tab] : 'waiting'
    chat = @client.whatsapp_chats.find_by(id: params[:id])
    messages = chat ? chat.messages.where('whatsapp_chat_messages.id > ?', params[:after].to_i).includes(:user) : []
    if chat && messages.any? { |m| m.inbound? }
      chat.update_columns(unread_count: 0)
      mark_read_later(chat)
    end
    render json: {
      list: render_to_string(partial: 'chats/list', formats: :html, locals: { chats: list_scope.limit(80), current: chat, tab: @tab }),
      messages: messages.map { |m| render_to_string(partial: 'chats/message', formats: :html, locals: { message: m }) },
      last_id: messages.last&.id,
      statuses: chat ? chat.messages.where(direction: 'out').where('updated_at > ?', 1.minute.ago).pluck(:id, :status).to_h : {},
      window_open: chat&.window_open?
    }
  end

  # Envia texto, anexo, nota interna ou modelo aprovado. Responde com o HTML da mensagem para a conversa.
  def create_message
    message =
      if params[:note].present? then add_note
      elsif params[:template_id].present? then send_template
      elsif params[:file].present? then send_file
      else send_text
      end
    render json: { html: render_to_string(partial: 'chats/message', formats: :html, locals: { message: }), id: message.id }
  rescue ArgumentError, Whatsapp::Cloud::Api::Error => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def assign
    user = assignable_users.find { |u| u.id == params[:user_id].to_i }
    @chat.update!(assigned_user: user, status: 'open')
    log_event(user ? "Conversa atribuída a #{user.name}" : 'Conversa sem atendente')
    redirect_to chats_path(id: @chat.id, tab: user == current_user ? 'mine' : params[:tab])
  end

  def close
    @chat.update!(status: 'closed', unread_count: 0)
    log_event("Conversa concluída por #{current_user.name}")
    redirect_to chats_path(tab: params[:tab].presence || 'waiting'), notice: 'Conversa concluída.'
  end

  def reopen
    @chat.update!(status: 'open')
    log_event("Conversa reaberta por #{current_user.name}")
    redirect_to chats_path(id: @chat.id, tab: 'waiting')
  end

  def tags
    list = params[:tags].to_s.split(',').map { |t| t.strip.first(30) }.compact_blank.uniq.first(10)
    @chat.update!(tags: list)
    redirect_to chats_path(id: @chat.id, tab: params[:tab])
  end

  # Mídia recebida ou enviada: baixa da Meta com o token da loja e repassa ao navegador.
  def media
    message = @chat.messages.find(params[:message_id])
    return head(:not_found) unless message.media?

    body, mime = Whatsapp::Cloud::Api.new(@client).download_media(message.media_id)
    response.headers['Cache-Control'] = 'private, max-age=86400'
    send_data body, type: mime.presence || 'application/octet-stream', disposition: 'inline',
                    filename: message.media_filename.presence || "whatsapp-#{message.id}"
  rescue Whatsapp::Cloud::Api::Error
    head :bad_gateway
  end

  # Nova conversa: só com modelo aprovado (a Meta não deixa começar com texto livre).
  def start
    phone = Whatsapp::Phone.normalize(params[:phone])
    return redirect_to(chats_path, alert: 'Telefone inválido. Use DDD + número.') unless phone

    @chat = WhatsappChat.for_phone(@client, phone)
    @chat.update!(status: 'open', assigned_user: current_user)
    send_template
    redirect_to chats_path(id: @chat.id, tab: 'mine')
  rescue ArgumentError, Whatsapp::Cloud::Api::Error => e
    redirect_to chats_path(id: @chat&.id), alert: "Não foi possível enviar: #{e.message}"
  end

  private

  def require_admin_while_soon
    redirect_to crm_path, notice: 'O chat do WhatsApp chega em breve.' unless current_user.admin?
  end

  def require_client!
    redirect_to crm_path, alert: 'Nenhum cliente selecionado.' unless @client
  end

  def set_chat
    @chat = @client.whatsapp_chats.find(params[:id])
  end

  def list_scope
    scope = WhatsappChat.for_tab(@tab, current_user).where(client: @client).includes(:assigned_user, :customer).recent
    return scope if params[:q].blank?

    term = "%#{ActiveRecord::Base.sanitize_sql_like(params[:q].to_s.strip)}%"
    digits = params[:q].to_s.gsub(/\D/, '')
    scope = scope.left_joins(:customer)
    if digits.length >= 4
      scope.where('whatsapp_chats.contact_name ILIKE :t OR customers.name ILIKE :t OR whatsapp_chats.phone LIKE :d',
                  t: term, d: "%#{digits}%")
    else
      scope.where('whatsapp_chats.contact_name ILIKE :t OR customers.name ILIKE :t', t: term)
    end
  end

  def load_chat_details
    @messages = @chat.messages.includes(:user).last(200)
    if @chat.unread_count.positive?
      @chat.update_columns(unread_count: 0)
      mark_read_later(@chat)
    end
    @assignable_users = assignable_users
    @quick_replies = @client.whatsapp_quick_replies.order(:shortcut)
    @templates = @client.whatsapp_templates.sendable.order(:label)
    @orders = @chat.customer ? Order.where(client_id: @client.id, customer_id: @chat.customer_id)
                                    .order(shopify_creation_date: :desc).limit(5) : []
    tail = @chat.phone.to_s.gsub(/\D/, '').last(8)
    @carts = @client.abandoned_checkouts.where("RIGHT(REGEXP_REPLACE(COALESCE(phone, ''), '\\D', '', 'g'), 8) = ?", tail)
                    .order(checkout_created_at: :desc).limit(3)
  end

  def assignable_users
    (User.where(client_id: @client.id).order(:name).to_a + [current_user]).uniq
  end

  def mark_read_later(chat)
    WhatsappChats::MarkReadJob.perform_later(chat.id)
  end

  def api = @api ||= Whatsapp::Cloud::Api.new(@client)

  def add_note
    body = params[:body].to_s.strip
    raise ArgumentError, 'Escreva a nota.' if body.blank?

    @chat.messages.create!(direction: 'out', kind: 'text', note: true, body:, user: current_user, sent_at: Time.current)
  end

  def send_text
    body = params[:body].to_s.strip
    raise ArgumentError, 'Escreva a mensagem.' if body.blank?
    raise ArgumentError, 'Passaram 24 horas da última mensagem do cliente: envie um modelo aprovado.' unless @chat.window_open?

    wamid = api.send_text(to: @chat.phone, body:, reply_to: params[:reply_to].presence)
    record_out(kind: 'text', body:, wamid:)
  end

  def send_file
    file = params[:file]
    raise ArgumentError, 'Arquivo maior que 16 MB.' if file.size > MAX_UPLOAD
    raise ArgumentError, 'Passaram 24 horas da última mensagem do cliente: envie um modelo aprovado.' unless @chat.window_open?

    mime = file.content_type.to_s
    kind = if mime.start_with?('image/') then 'image'
           elsif mime.start_with?('video/') then 'video'
           elsif mime.start_with?('audio/') then 'audio'
           else 'document'
           end
    media_id = api.upload_media(file:, mime:)
    caption = params[:body].to_s.strip.presence
    wamid = api.send_media(to: @chat.phone, kind:, media_id:, caption:, filename: file.original_filename)
    record_out(kind:, body: caption, wamid:, media_id:, media_mime: mime, media_filename: file.original_filename)
  end

  def send_template
    template = @client.whatsapp_templates.sendable.find_by(id: params[:template_id])
    raise ArgumentError, 'Escolha um modelo aprovado.' unless template

    first_name = (@chat.customer&.first_name.presence || @chat.display_name).to_s.split.first
    first_name = 'cliente' if first_name.blank? || first_name.start_with?('+')
    wamid = api.send_template(to: @chat.phone, name: template.name, language: template.language,
                              body_params: template.uses_variable? ? [first_name] : [])
    record_out(kind: 'template', body: template.preview_body(first_name), wamid:, source_label: "Modelo: #{template.label}")
  end

  def record_out(**attrs)
    message = @chat.messages.create!(direction: 'out', status: 'sent', user: current_user, source: 'chat',
                                     sent_at: Time.current, **attrs)
    @chat.update_columns(last_message_at: message.sent_at, last_message_preview: message.preview.to_s.first(140),
                         assigned_user_id: @chat.assigned_user_id || current_user.id, status: 'open', updated_at: Time.current)
    message
  end

  # Linha de sistema na conversa (atribuição, conclusão): nota sem usuário, não vai para o cliente.
  def log_event(text)
    @chat.messages.create!(direction: 'out', kind: 'text', note: true, source: 'system', body: text, sent_at: Time.current)
  end
end
