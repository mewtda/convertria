# Formulário da aba "Disponibilidade em loja" das automações personalizadas (CustomAutomations::StoreAvailability).
class StoreAvailabilitySettingsController < ApplicationController
  include ClientScoped

  before_action :set_client

  def update
    unless CustomAutomations::StoreAvailability.available_for?(@client)
      return redirect_to(custom_automations_path, alert: 'Automação indisponível para este cliente.')
    end

    fields = params.require(:store).permit(*CustomAutomations::StoreAvailability::FIELDS)
    saved = CustomAutomations::StoreAvailability.new(@client).update(fields)
    flash_message = saved ? { notice: 'Dados da loja salvos.' } : { alert: 'Confira o nome da loja, o WhatsApp com DDD e o link do mapa (https).' }
    redirect_to custom_automations_path(tab: CustomAutomations::StoreAvailability::KIND), **flash_message
  end
end
