# Tabela de medidas de uma modelagem. Cada linha (row) é um tamanho com a faixa de cada medida do corpo em cm:
#   { "size" => "M/38-40", "values" => { "busto" => [88, 96], "cintura" => [70, 78], "quadril" => [96, 104] } }
# O tamanho precisa ter o mesmo nome da variação na Shopify (é ele que o provador seleciona na página).
# Produto usa a tabela quando o id dele está em product_ids; senão, ganha a que combina tipo de produto e tag,
# depois só o tipo, depois só a tag. Produto com a tag "Masculino" ou "Feminino" (uma delas) só usa tabela desse público.
class SizeChart < ApplicationRecord
  MEASURES = { 'busto' => 'Busto', 'cintura' => 'Cintura', 'quadril' => 'Quadril',
               'comprimento' => 'Comprimento', 'ombro' => 'Ombro', 'manga' => 'Manga' }.freeze
  BODY_MEASURES = %w[busto cintura quadril].freeze
  GENDERS = { 'feminino' => 'Feminino', 'masculino' => 'Masculino' }.freeze

  belongs_to :client
  has_many :events, class_name: 'SizeChartEvent', dependent: :nullify

  scope :active, -> { where(active: true) }

  validates :name, presence: true, length: { maximum: 80 }
  validates :gender, inclusion: { in: GENDERS.keys }
  validate :valid_measures_and_rows

  before_validation :normalize

  def self.for_product(client, product_id: nil, product_type: nil, tags: [])
    charts = client.size_charts.active.order(:id).to_a
    id = product_id.to_s
    type = product_type.to_s.strip.downcase
    tag_set = Array(tags).map { |t| t.to_s.strip.downcase }
    chosen = charts.find { |c| id.present? && c.product_ids.include?(id) }
    return chosen if chosen

    genders = GENDERS.keys & tag_set
    charts.select! { |c| c.gender == genders.first } if genders.one?
    charts.map { |c| [c.match_score(type, tag_set), c] }.select { |score, _| score.positive? }
          .min_by { |score, c| [-score, c.id] }&.last
  end

  # 3 = tipo e tag, 2 = só o tipo, 1 = só a tag, 0 = não serve.
  def match_score(type, tags)
    (type.present? && product_types.map(&:downcase).include?(type) ? 2 : 0) + (product_tags.map(&:downcase).intersect?(tags) ? 1 : 0)
  end

  def sizes = rows.map { |row| row['size'] }
  def measure_label(key) = MEASURES.fetch(key, key.to_s.capitalize)
  def range_for(size, measure) = rows.find { |r| r['size'] == size }&.dig('values', measure)

  def range_text(range)
    return '—' if range.blank?

    range.first == range.last ? fmt(range.first) : "#{fmt(range.first)} - #{fmt(range.last)}"
  end

  # Texto "84-88" ou "84" do formulário → [84.0, 88.0]; vazio → nil.
  def self.parse_range(text)
    numbers = text.to_s.tr(',', '.').scan(/\d+(?:\.\d+)?/).map(&:to_f)
    return if numbers.empty?

    [numbers.min, numbers.max]
  end

  private

  def fmt(number) = number.to_f == number.to_i ? number.to_i.to_s : number.to_s.tr('.', ',')

  def normalize
    self.measures = Array(measures).map(&:to_s).select { |m| MEASURES.key?(m) }.uniq
    self.product_types = clean_list(product_types)
    self.product_tags = clean_list(product_tags)
    self.product_ids = clean_list(product_ids).map { |id| id.gsub(/\D/, '') }.compact_blank
    self.rows = Array(rows).filter_map do |row|
      size = row['size'].to_s.strip
      next if size.blank?

      values = measures.index_with { |m| Array(row.dig('values', m)).presence&.map(&:to_f) }.compact
      { 'size' => size, 'values' => values }
    end
  end

  def clean_list(list)
    (list.is_a?(String) ? list.split(',') : Array(list)).map { |v| v.to_s.strip }.compact_blank.uniq
  end

  def valid_measures_and_rows
    errors.add(:measures, 'escolha ao menos uma medida') if measures.empty?
    errors.add(:rows, 'precisa de ao menos um tamanho') if rows.empty?
    errors.add(:rows, 'tem tamanho repetido') if sizes.uniq.size != sizes.size
    rows.each do |row|
      row['values'].each do |measure, (low, high)|
        errors.add(:rows, "#{row['size']}: #{measure_label(measure)} inválido") if low.to_f <= 0 || high.to_f < low.to_f
      end
    end
  end
end
