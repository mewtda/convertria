module Flows
  # Gatilho "Entrou no segmento": compara quem está no segmento agora com quem o funil já viu
  # (flow_segment_members). Quem é novo entra no funil e passa a constar como visto (não entra de novo).
  class SegmentTrigger
    def initialize(flow)
      @flow = flow
    end

    def call
      segment = flow.segment
      return unless segment

      seen = flow.segment_members.select(:customer_profile_id)
      segment.profiles.where.not(id: seen).find_each do |profile|
        FlowSegmentMember.insert_all([{ flow_id: flow.id, customer_profile_id: profile.id, created_at: Time.current,
                                        updated_at: Time.current }], unique_by: %i[flow_id customer_profile_id])
        Flows::Enroll.call(flow, profile:)
      end
    end

    private

    attr_reader :flow
  end
end
