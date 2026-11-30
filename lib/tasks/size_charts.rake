# Importa as tabelas de medidas padrão (tabela brasileira feminina, com os tamanhos que cada loja vende).
#   bin/rails size_charts:import            → todas as lojas ativas sem tabela
#   bin/rails size_charts:import[37]        → só a loja 37
namespace :size_charts do
  desc 'Cria as tabelas de medidas padrão nas lojas (não mexe nas que já existem)'
  task :import, [:client_id] => :environment do |_task, args|
    scope = args[:client_id].present? ? Client.where(id: args[:client_id]) : Client.where(active: true)
    scope.find_each do |client|
      created = SizeCharts::DefaultTables.new(client).call
      puts "#{client.name}: #{created.size} tabela(s) criada(s) #{created.map(&:name).join(', ')}"
    end
  end
end
