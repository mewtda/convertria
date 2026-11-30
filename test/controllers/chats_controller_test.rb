require 'test_helper'

class ChatsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Profile.find_or_create_by!(id: Profile::ADMIN) { |p| p.name = 'Admin' }
    @client = Client.create!(name: 'Loja', email: "loja-#{SecureRandom.hex(4)}@example.com",
                             whatsapp_cloud_phone_number_id: 'PN1', whatsapp_cloud_business_account_id: 'W', whatsapp_cloud_access_token: 't')
    @user = User.create!(name: 'Bia Atendente', email: "u-#{SecureRandom.hex(4)}@example.com", password: 'password123',
                         password_confirmation: 'password123', profile_id: Profile::ADMIN, client: @client)
    sign_in @user
    @chat = WhatsappChat.for_phone(@client, '+5516991112222', name: 'Ana')
    @chat.messages.create!(direction: 'in', kind: 'text', body: 'Oi, tem o vestido no M?', wamid: 'wamid.IN',
                           sent_at: 10.minutes.ago)
    @chat.update!(last_inbound_at: 10.minutes.ago, last_message_at: 10.minutes.ago, unread_count: 1,
                  last_message_preview: 'Oi, tem o vestido no M?')
  end

  def fake_api(calls)
    api = Object.new
    api.define_singleton_method(:send_text) { |**kw| calls << [:text, kw]; 'wamid.T' }
    api.define_singleton_method(:send_template) { |**kw| calls << [:template, kw]; 'wamid.TPL' }
    api.define_singleton_method(:mark_read) { |*| true }
    api.define_singleton_method(:configured?) { true }
    api
  end

  test 'caixa de entrada lista a conversa aguardando e abre a conversa zerando as não lidas' do
    get chats_path
    assert_response :success
    assert_includes response.body, 'Ana'

    assert_enqueued_with(job: WhatsappChats::MarkReadJob) { get chats_path(id: @chat.id) }
    assert_includes response.body, 'Oi, tem o vestido no M?'
    assert_includes response.body, 'Janela de resposta aberta'
    assert_equal 0, @chat.reload.unread_count
  end

  test 'responde com texto dentro da janela e assume a conversa' do
    calls = []
    Whatsapp::Cloud::Api.stub(:new, fake_api(calls)) do
      post chat_messages_path(@chat), params: { body: 'Tem sim!' }, as: :json
    end
    assert_response :success
    assert_equal [:text, { to: '+5516991112222', body: 'Tem sim!', reply_to: nil }], calls.sole
    message = @chat.messages.last
    assert_equal 'wamid.T', message.wamid
    assert_equal @user, message.user
    assert_equal @user, @chat.reload.assigned_user
  end

  test 'fora da janela de 24h recusa texto e aceita modelo aprovado' do
    @chat.update!(last_inbound_at: 2.days.ago)
    template = @client.whatsapp_templates.create!(label: 'Volta', body: 'Oi {{1}}, tudo bem?', status: 'approved')
    calls = []
    Whatsapp::Cloud::Api.stub(:new, fake_api(calls)) do
      post chat_messages_path(@chat), params: { body: 'oi' }, as: :json
      assert_response :unprocessable_entity
      assert_match '24 horas', response.parsed_body['error']

      post chat_messages_path(@chat), params: { template_id: template.id }, as: :json
    end
    assert_response :success
    assert_equal :template, calls.sole.first
    assert_equal ['Ana'], calls.sole.last[:body_params]
    assert_equal 'Oi Ana, tudo bem?', @chat.messages.last.body
  end

  test 'nota interna não vai para o WhatsApp' do
    Whatsapp::Cloud::Api.stub(:new, ->(*) { raise 'não devia chamar a Meta' }) do
      post chat_messages_path(@chat), params: { body: 'cliente pediu troca', note: '1' }, as: :json
    end
    assert_response :success
    assert @chat.messages.last.note?
  end

  test 'atribuir, etiquetar e concluir' do
    patch assign_chat_path(@chat), params: { user_id: @user.id }
    assert_equal @user, @chat.reload.assigned_user
    get chats_path(tab: 'mine')
    assert_includes response.body, 'Ana'

    patch tags_chat_path(@chat), params: { tags: 'troca, vip, troca' }
    assert_equal %w[troca vip], @chat.reload.tags

    patch close_chat_path(@chat)
    assert_equal 'closed', @chat.reload.status
    assert_includes @chat.messages.last.body, 'Conversa concluída'
  end

  test 'atualização automática traz mensagens novas' do
    last = @chat.messages.last
    @chat.messages.create!(direction: 'in', kind: 'text', body: 'E no G?', wamid: 'wamid.IN2', sent_at: Time.current)

    get poll_chats_path(id: @chat.id, after: last.id), as: :json
    assert_response :success
    assert_equal 1, response.parsed_body['messages'].size
    assert_includes response.parsed_body['messages'].first, 'E no G?'
    assert_includes response.parsed_body['list'], 'Ana'
  end

  test 'em breve: lojista ainda não entra no chat' do
    Profile.find_or_create_by!(id: Profile::USER) { |p| p.name = 'User' }
    lojista = User.create!(name: 'Lojista', email: "l-#{SecureRandom.hex(4)}@example.com", password: 'password123',
                           password_confirmation: 'password123', profile_id: Profile::USER, client: @client)
    sign_in lojista
    get chats_path
    assert_redirected_to crm_path
    assert_match 'em breve', flash[:notice]
  end

  test 'não abre conversa de outra loja' do
    other = Client.create!(name: 'Outra', email: "o-#{SecureRandom.hex(4)}@example.com")
    chat = WhatsappChat.for_phone(other, '+5511988887777')
    patch close_chat_path(chat)
    assert_response :not_found
  end

  test 'respostas rápidas' do
    post whatsapp_quick_replies_path, params: { whatsapp_quick_reply: { shortcut: '/Prazo', body: 'Entregamos em 5 dias.' } }
    reply = @client.whatsapp_quick_replies.sole
    assert_equal 'prazo', reply.shortcut
    get chats_path(id: @chat.id)
    assert_includes response.body, 'data-quick="prazo"'
  end
end
