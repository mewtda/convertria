module PreSale
  # O que a loja fez com um pedido de pré-venda: atendido, ou não atendido com a justificativa.
  # Vale para todos os itens de pré-venda do pedido e põe a tag correspondente no pedido da Shopify
  # (tirando a outra, se a decisão mudou).
  class SetOutcome
    OUTCOMES = %w[atendido nao_atendido].freeze
    TAGS = { 'atendido' => 'pré-venda atendida', 'nao_atendido' => 'pré-venda não atendida' }.freeze
    LABELS = { 'atendido' => 'Atendido', 'nao_atendido' => 'Não atendido' }.freeze

    Result = Struct.new(:ok, :error, keyword_init: true)

    def self.call(...) = new(...).call

    def self.label(outcome) = LABELS.fetch(outcome, 'Pendente')

    def initialize(client, order_id:, outcome:, note: nil, api: nil)
      @client = client
      @order_id = order_id.to_i
      @outcome = outcome.to_s
      @note = note.to_s.strip.first(500)
      @api = api || ShopifyApi.new(client)
    end

    def call
      return fail('Escolha atendido ou não atendido.') unless OUTCOMES.include?(@outcome)
      return fail('Escreva por que o pedido não foi atendido.') if @outcome == 'nao_atendido' && @note.blank?

      items = @client.pre_sale_order_items.where(shopify_order_id: @order_id)
      return fail('Pedido de pré-venda não encontrado.') unless items.exists?

      @api.add_order_tag(@order_id, TAGS[@outcome])
      (TAGS.keys - [@outcome]).each { |other| @api.remove_order_tag(@order_id, TAGS[other]) }
      items.update_all(outcome: @outcome, outcome_note: @outcome == 'nao_atendido' ? @note : nil,
                       outcome_at: Time.current, updated_at: Time.current)
      Result.new(ok: true)
    rescue ShopifyApi::Error => e
      fail("A Shopify não aceitou a tag: #{e.message}")
    end

    private

    def fail(message) = Result.new(ok: false, error: message)
  end
end
