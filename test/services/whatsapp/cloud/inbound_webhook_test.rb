require 'test_helper'

class Whatsapp::Cloud::InboundWebhookTest < ActiveSupport::TestCase
  def setup
    @client = Client.create!(name: 'Loja', email: "loja-#{SecureRandom.hex(4)}@example.com",
                             whatsapp_cloud_phone_number_id: 'PN1', whatsapp_cloud_business_account_id: 'W', whatsapp_cloud_access_token: 't')
  end

  def payload(messages, phone_number_id: 'PN1', name: 'Ana Souza')
    { 'entry' => [{ 'changes' => [{ 'value' => {
      'metadata' => { 'phone_number_id' => phone_number_id },
      'contacts' => [{ 'wa_id' => '5516991112222', 'profile' => { 'name' => name } }],
      'messages' => messages
    } }] }] }
  end

  test 'cria a conversa com o nome do contato e guarda texto e imagem, sem duplicar reentrega' do
    customer = Customer.create!(name: 'Ana Souza Silva', phone: '(16) 9111-2222', client: @client, shopify_customer_id: 'c1')
    text = { 'from' => '5516991112222', 'id' => 'wamid.1', 'timestamp' => 1.minute.ago.to_i.to_s, 'type' => 'text',
             'text' => { 'body' => 'Oi, meu pedido chegou?' } }
    image = { 'from' => '5516991112222', 'id' => 'wamid.2', 'timestamp' => Time.current.to_i.to_s, 'type' => 'image',
              'image' => { 'id' => 'MEDIA1', 'mime_type' => 'image/jpeg', 'caption' => 'olha' } }

    Whatsapp::Cloud::InboundWebhook.process(payload([text, image]))
    Whatsapp::Cloud::InboundWebhook.process(payload([text]))

    chat = @client.whatsapp_chats.sole
    assert_equal '+5516991112222', chat.phone
    assert_equal 'Ana Souza', chat.contact_name
    assert_equal customer, chat.customer
    assert_equal 2, chat.messages.count
    assert_equal 2, chat.unread_count
    assert chat.window_open?
    assert_equal %w[text image], chat.messages.map(&:kind)
    assert_equal 'MEDIA1', chat.messages.last.media_id
    assert_equal 'olha', chat.last_message_preview
  end

  test 'ignora número de outra loja e reabre conversa concluída quando o cliente responde' do
    Whatsapp::Cloud::InboundWebhook.process(payload([{ 'from' => '5516991112222', 'id' => 'x', 'type' => 'text', 'text' => { 'body' => 'a' } }],
                                                    phone_number_id: 'OUTRO'))
    assert_equal 0, WhatsappChat.count

    chat = WhatsappChat.for_phone(@client, '+5516991112222')
    chat.update!(status: 'closed')
    Whatsapp::Cloud::InboundWebhook.process(payload([{ 'from' => '5516991112222', 'id' => 'y', 'type' => 'button',
                                                       'button' => { 'text' => 'Quero' } }]))
    assert_equal 'open', chat.reload.status
    assert_equal 'Quero', chat.messages.last.body
  end

  test 'status da Meta atualiza a mensagem enviada pelo chat' do
    chat = WhatsappChat.for_phone(@client, '+5516991112222')
    message = chat.messages.create!(direction: 'out', kind: 'text', body: 'oi', wamid: 'wamid.OUT', status: 'sent', sent_at: Time.current)

    Whatsapp::Cloud::StatusWebhook.process({ 'entry' => [{ 'changes' => [{ 'value' => { 'statuses' => [
      { 'id' => 'wamid.OUT', 'status' => 'read', 'timestamp' => Time.current.to_i.to_s }
    ] } }] }] })

    assert_equal 'read', message.reload.status
  end

  test 'mensagem automática entra no histórico sem abrir a conversa' do
    WhatsappChats::LogOutbound.call(@client, phone: '+5516991112222', body: 'Seu carrinho', wamid: 'wamid.AUTO',
                                             source: 'cart_recovery', label: 'Automação: recuperação de carrinho')
    chat = @client.whatsapp_chats.sole
    assert_equal 'closed', chat.status
    assert_equal 'Automação: recuperação de carrinho', chat.messages.sole.source_label
    assert_nil WhatsappChats::LogOutbound.call(@client, phone: nil, body: 'x', wamid: 'w', source: 's', label: 'l')
  end
end
