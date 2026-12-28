namespace :frete do
  # Recebe pela entrada padrão a linha CORREIOS:{json} gerada por bin/frete-credenciais-pode-trocar.
  # Nunca imprime os valores; no fim, mostra só se a cotação de teste funcionou.
  desc 'Grava no módulo Frete as credenciais dos Correios vindas do Pode Trocar (CLIENTE=slug)'
  task importar_correios: :environment do
    line = $stdin.each_line.find { |l| l.start_with?('CORREIOS:') } or abort 'Nenhuma credencial recebida do Pode Trocar.'
    data = JSON.parse(line.delete_prefix('CORREIOS:'))
    abort 'As credenciais vieram incompletas.' if data.values_at('user', 'access_code', 'postcard').any?(&:blank?)

    client = Client.find_by!(slug: ENV.fetch('CLIENTE'))
    setting = client.shipping_setting || client.build_shipping_setting
    setting.update!(correios_user: data['user'], correios_access_code: data['access_code'], correios_postcard: data['postcard'])

    result = Shipping::Quote.new(setting, cep: '01310100', source: 'simulator',
                                          items: [{ 'product_id' => '0', 'quantity' => 1, 'grams' => 500, 'price_cents' => 10_000 }]).call
    puts "Credenciais gravadas para #{client.name}."
    puts result.outcome == 'success' ? "Cotação de teste: #{result.options.map { |o| "#{o[:name]} #{o[:price_formatted]}" }.join(', ')}" : "A cotação de teste falhou: #{result.error || result.outcome}"
  end
end
