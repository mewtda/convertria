# Resposta rápida do chat: digitando "/atalho" na caixa de texto, o texto entra pronto.
class WhatsappQuickReply < ApplicationRecord
  belongs_to :client

  before_validation { self.shortcut = shortcut.to_s.strip.delete_prefix('/').parameterize.presence }

  validates :shortcut, presence: true, uniqueness: { scope: :client_id }
  validates :body, presence: true
end
