module Flows
  # Leva uma pessoa (FlowRun) pela árvore do funil até parar numa espera, numa falha temporária ou no fim.
  # Antes de cada envio confere a saída por compra. Chamado com a run travada (ver Flows::AdvanceJob).
  class Runner
    MAX_STEPS = 50
    SENDERS = { 'email' => Flows::Senders::Email, 'whatsapp' => Flows::Senders::Whatsapp }.freeze

    def initialize(run, senders: SENDERS, now: Time.current)
      @run = run
      @flow = run.flow
      @senders = senders
      @now = now
    end

    def advance!
      run.with_lock do
        next unless run.active? && flow.live?
        next if run.next_run_at && run.next_run_at > now

        walk
      end
    end

    private

    attr_reader :run, :flow, :senders, :now

    def definition = @definition ||= flow.parsed_definition
    def conditions = @conditions ||= Flows::Conditions.new(run)

    def walk
      MAX_STEPS.times do
        id = run.current_step_id
        return run.finish!('completed') if id.nil?

        step = definition.step(id)
        unless step
          found, replacement = definition.resolve_removed(id)
          return run.finish!('exited', 'Passo removido do funil') unless found

          run.update!(current_step_id: replacement)
          next
        end
        return run.finish!('exited', 'Comprou') if send_step?(step) && flow.exit_on_purchase? && conditions.purchased_since_entry?

        stop = perform(id, step)
        return if stop
      end
      run.save!
    end

    def send_step?(step) = Flows::Definition::SEND_TYPES.include?(step['type'])

    # Devolve true quando a run para aqui (espera ou nova tentativa).
    def perform(id, step)
      case step['type']
      when 'delay'
        move(id, step['next'], next_run_at: now + delay_for(step))
        true
      when 'split', 'trigger_split'
        move(id, conditions.met?(step['condition']) ? step['yes'] : step['no'])
        false
      else
        result = senders.fetch(step['type']).new(run, id).deliver
        if result.is_a?(Array)
          run.update!(next_run_at: result.last)
          true
        else
          move(id, step['next'], result:)
          false
        end
      end
    end

    def move(id, next_id, next_run_at: now, result: nil)
      entry = { 'step_id' => id, 'at' => now.iso8601 }
      entry['result'] = result.to_s if result
      run.update!(current_step_id: next_id.presence, next_run_at:, path: run.path + [entry])
    end

    def delay_for(step)
      step['amount'].to_i.public_send(step['unit'].presence_in(Flows::Definition::UNITS.keys) || 'days')
    end
  end
end
