module CustomAutomations
  # Linhas coladas da ordem de compra: "SKU;quantidade;valor unitário" (ou separadas por tabulação, como sai da planilha).
  # Números ambíguos são recusados: numa nota fiscal, "1.234" não pode ser adivinhado.
  class PurchaseLines
    attr_reader :lines, :errors

    def initialize(text)
      @errors = []
      rows = text.to_s.lines.map(&:strip).compact_blank
      rows.shift if rows.first.to_s.match?(/\A\s*(sku|c[oó]digo)\b/i)
      @lines = rows.each_with_index.filter_map { |row, index| parse(row, index + 1) }
      @errors << 'Cole ao menos uma linha.' if rows.empty?
    end

    private

    def parse(row, number)
      sku, quantity, value, *extra = row.split(/[;\t]/).map(&:strip)
      quantity = decimal(quantity)
      value = decimal(value)
      return { 'sku' => sku, 'quantity' => quantity.to_s('F'), 'unit_value' => value.to_s('F') } if sku.present? && quantity&.positive? && value&.positive? && extra.compact_blank.empty?

      @errors << "Linha #{number}: use SKU;quantidade;valor, com números como 10 e 189,90."
      nil
    end

    def decimal(text)
      text = text.to_s.delete_prefix('R$').strip
      return text.delete('.').tr(',', '.').to_d if text.match?(/\A(\d+|\d{1,3}(\.\d{3})+),\d{1,4}\z/)
      return if text.match?(/\A\d{1,3}(\.\d{3})+\z/)

      text.to_d if text.match?(/\A\d+(\.\d{1,4})?\z/)
    end
  end
end
