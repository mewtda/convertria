module Flows
  # A cada 5 minutos: inscreve nos funis ativos quem disparou o gatilho. O segmento é recalculado no máximo
  # a cada SEGMENT_EVERY (enrolled_until guarda a última verificação).
  class EnrollJob < ApplicationJob
    queue_as :default
    SEGMENT_EVERY = 15.minutes

    def perform
      Flow.live.joins(:client).merge(Client.where(active: true)).find_each do |flow|
        enroll(flow)
      rescue StandardError => e
        Rails.logger.error "[Flows::EnrollJob] Funil #{flow.id}: #{e.class}: #{e.message}"
      end
    end

    private

    def enroll(flow)
      if flow.checkout_trigger?
        Flows::CheckoutTrigger.new(flow).call
      elsif flow.enrolled_until.nil? || flow.enrolled_until <= SEGMENT_EVERY.ago
        Flows::SegmentTrigger.new(flow).call
        flow.update_columns(enrolled_until: Time.current)
      end
    end
  end
end
