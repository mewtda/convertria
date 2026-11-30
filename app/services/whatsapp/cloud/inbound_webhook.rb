module Whatsapp
  module Cloud
    # Mensagens que os clientes mandam para o número da loja (webhook da Meta, field "messages", value.messages).
    # A loja é achada pelo Phone Number ID (value.metadata.phone_number_id). Cada mensagem entra na conversa
    # do telefone; o id da Meta (wamid) é único, então reentregas do webhook não duplicam.
    module InboundWebhook
      module_function

      def process(payload)
        Array(payload['entry']).flat_map { |entry| Array(entry['changes']) }.each do |change|
          value = change['value'] || {}
          messages = Array(value['messages'])
          next if messages.empty?

          client = Client.find_by(whatsapp_cloud_phone_number_id: value.dig('metadata', 'phone_number_id').to_s.presence)
          next unless client

          names = Array(value['contacts']).to_h { |c| [c['wa_id'].to_s, c.dig('profile', 'name')] }
          messages.each { |message| store(client, message, names[message['from'].to_s]) }
        end
      end

      def store(client, message, name)
        return if message['id'].blank? || message['from'].blank?
        return if WhatsappChatMessage.exists?(wamid: message['id'])

        chat = WhatsappChat.for_phone(client, "+#{message['from']}", name:)
        record = chat.messages.create!(direction: 'in', wamid: message['id'], status: 'received',
                                       reply_to_wamid: message.dig('context', 'id'),
                                       sent_at: message['timestamp'].present? ? Time.zone.at(message['timestamp'].to_i) : Time.current,
                                       **content(message))
        chat.touch_with!(record)
      rescue ActiveRecord::RecordNotUnique
        nil
      end

      # Tipo, texto e mídia de cada formato que a Meta manda.
      def content(message)
        type = message['type'].to_s
        case type
        when 'text' then { kind: 'text', body: message.dig('text', 'body') }
        when 'image', 'video', 'audio', 'document', 'sticker'
          media = message[type] || {}
          { kind: type, body: media['caption'], media_id: media['id'], media_mime: media['mime_type'],
            media_filename: media['filename'] }
        when 'button' then { kind: 'button', body: message.dig('button', 'text') }
        when 'interactive'
          reply = message.dig('interactive', 'button_reply') || message.dig('interactive', 'list_reply') || {}
          { kind: 'button', body: reply['title'] }
        when 'reaction' then { kind: 'reaction', body: message.dig('reaction', 'emoji') }
        when 'location'
          loc = message['location'] || {}
          { kind: 'location', body: [loc['name'], loc['address'], "#{loc['latitude']},#{loc['longitude']}"].compact_blank.join(' — ') }
        when 'contacts'
          contact = Array(message['contacts']).first || {}
          { kind: 'contacts', body: [contact.dig('name', 'formatted_name'), contact.dig('phones', 0, 'phone')].compact.join(' ') }
        else { kind: 'unsupported', body: 'Mensagem em formato que o painel ainda não mostra.' }
        end
      end
    end
  end
end
