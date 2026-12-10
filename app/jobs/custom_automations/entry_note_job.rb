module CustomAutomations
  # Um passo da nota de entrada, já reservado pelo clique (TinyEntryNote#claim!).
  class EntryNoteJob < ApplicationJob
    queue_as :default
    sidekiq_options retry: false if respond_to?(:sidekiq_options)

    def perform(note_id, step)
      EntryNote.new(TinyEntryNote.find(note_id)).run(step)
    end
  end
end
