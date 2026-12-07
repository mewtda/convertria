module Flows
  # Coloca uma pessoa no começo de um funil. Devolve a FlowRun ou nil (modo teste, já está no funil, sem contato).
  class Enroll
    def self.call(flow, profile: nil, checkout: nil) = new(flow, profile:, checkout:).call

    def initialize(flow, profile:, checkout:)
      @flow = flow
      @checkout = checkout
      @profile = profile || profile_for_checkout
    end

    def call
      email = (checkout&.email.presence || profile&.email).to_s.strip.downcase.presence
      phone = checkout&.phone.presence || profile&.phone.presence
      return if email.nil? && phone.nil?
      return unless allowed_by_test_mode?(email, phone)
      return if already_in_flow?(email, phone)

      flow.runs.create!(client: flow.client, customer_profile: profile, abandoned_checkout: checkout, email:, phone:,
                        name: name, current_step_id: flow.parsed_definition.start, next_run_at: Time.current,
                        entered_at: Time.current)
    rescue ActiveRecord::RecordNotUnique
      nil
    end

    private

    attr_reader :flow, :checkout, :profile

    # A mesma pessoa (cadastro, e-mail ou telefone) só tem uma passagem ativa por funil.
    def already_in_flow?(email, phone)
      active = flow.runs.active
      (profile && active.exists?(customer_profile_id: profile.id)) ||
        (email && active.exists?(email:)) || (phone && active.exists?(phone:))
    end

    def name
      checkout&.customer_name.presence || checkout&.customer&.name.presence || profile&.name
    end

    def profile_for_checkout
      return unless checkout

      profiles = CustomerProfile.where(client_id: flow.client_id)
      if checkout.customer_id
        found = profiles.where('customer_id = :id OR :id = ANY(merged_customer_ids)', id: checkout.customer_id).first
        return found if found
      end
      email = checkout.email.to_s.strip.downcase.presence
      email && profiles.where('LOWER(email) = ?', email).first
    end

    def allowed_by_test_mode?(email, phone)
      return true unless flow.test_mode?

      test_email = flow.test_email.to_s.strip.downcase.presence
      test_phone = ::Whatsapp::Phone.normalize(flow.test_phone)
      (test_email && email == test_email) || (test_phone && ::Whatsapp::Phone.normalize(phone) == test_phone)
    end
  end
end
