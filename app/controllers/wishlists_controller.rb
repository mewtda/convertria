require 'csv'

# Loja › Favoritos: o que as clientes salvam na bandeirinha dos cards da loja (Wishlists::Report) — números do
# período, produtos mais favoritados e as clientes logadas com favoritos (e se já compraram), com planilha.
class WishlistsController < ApplicationController
  include ClientScoped

  PeriodView = Struct.new(:from, :to, :preset) do
    def days = (to - from).to_i + 1
  end

  before_action :set_client
  before_action :require_client!

  def index
    @report = Wishlists::Report.new(client: @client, preset: params[:p], from: params[:de], to: params[:ate])
    @period = PeriodView.new(@report.from, @report.to, @report.preset)
    @only = params[:so].presence_in(%w[nao_comprou])
    @customers = @report.customer_rows(only: @only)
    @access_error = @client.customer_wishlists.where("shopify_error ILIKE '%access%' OR shopify_error ILIKE '%scope%'").exists?

    respond_to do |format|
      format.html
      format.csv { send_data customers_csv, filename: "favoritos-#{@client.slug}-#{Date.current}.csv", type: 'text/csv' }
    end
  end

  private

  def require_client!
    redirect_to crm_path, alert: 'Nenhum cliente selecionado.' unless @client
  end

  def customers_csv
    CSV.generate(col_sep: ';') do |csv|
      csv << ['Cliente', 'E-mail', 'Telefone', 'ID Shopify', 'Favoritos', 'Produtos', 'Comprou algum', 'Atualizado em']
      @customers.each do |row|
        csv << [row.name, row.customer&.email, row.customer&.phone, row.wishlist.shopify_customer_id, row.products.size,
                row.products.map { |p| p.respond_to?(:shopify_product_name) ? p.shopify_product_name : "Produto #{p}" }.join(' | '),
                row.bought? ? 'Sim' : 'Não', I18n.l(row.wishlist.updated_at, format: '%d/%m/%Y %H:%M')]
      end
    end
  end
end
