require 'test_helper'

# Notas de Entrada dentro do app Shopify da loja.
class ShopifyEntryNotesControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @client = Client.create!(name: 'FernandaFarah', email: "f-#{SecureRandom.hex(4)}@example.com", shopify_shop_url: "ff-#{SecureRandom.hex(3)}.myshopify.com",
                             shopify_api_key: "key-#{SecureRandom.hex(4)}", shopify_api_secret: 'segredo', shopify_access_token: 'shpat',
                             shopify_app_modules: %w[notas_entrada])
    matriz = @client.tiny_accounts.create!(name: '01 - Matriz', cnpj: '20203489000106')
    ecommerce = @client.tiny_accounts.create!(name: '03 - E-commerce', cnpj: '20203489000378')
    @note = @client.tiny_entry_notes.create!(source_account: matriz, source_note_id: '1', tiny_account: ecommerce, access_key: 'k',
                                             number: '6531', series: '2', xml: '<x/>', status: 'imported', in_note_id: '9')
  end

  def bearer
    token = JWT.encode({ dest: "https://#{@client.shopify_shop_url}", aud: @client.shopify_api_key, sub: '1', exp: 1.minute.from_now.to_i }, 'segredo', 'HS256')
    { 'Authorization' => "Bearer #{token}" }
  end

  def path(name = '', **params) = public_send("shopify_app_entry_notes#{name}_path", client_slug: @client.slug, **params)

  test 'página no menu do app, lista e botão de lançar estoque pelo session token' do
    get path
    assert_response :success
    assert_select "s-app-nav s-link[href='#{path}']", text: 'Notas de Entrada'

    get path('_data')
    assert_response :unauthorized

    get path('_data'), headers: bearer
    note = response.parsed_body['notes'].sole
    assert_equal ['6531', 'post_stock', '01 - Matriz → 03 - E-commerce'], note.values_at('number', 'next_step', 'route')

    assert_enqueued_jobs(1, only: CustomAutomations::EntryNoteJob) do
      2.times { post path('_run', id: @note.id, step: 'post_stock'), headers: bearer, as: :json }
    end
    assert_response :unprocessable_entity
    assert_equal 'posting', @note.reload.status
  end

  test 'filtro por período, páginas e estoque já lançado' do
    @note.update!(issued_at: Time.zone.parse('2026-10-05 10:00'))
    get path('_data', periodo: '7d'), headers: bearer
    body = response.parsed_body
    assert_equal [[], '7d', 1, 0], [body['notes'], body.dig('period', 'key'), body['pages'], body['total']]
    assert_equal 'outubro de 2026', body.dig('period', 'options', '2026-10')

    get path('_data', periodo: '2026-10'), headers: bearer
    assert_equal [true], response.parsed_body['notes'].map { |n| n['stock_markable'] }

    assert_no_enqueued_jobs { post path('_stock_posted', id: @note.id), headers: bearer, as: :json }
    assert_response :success
    assert_equal 'completed', @note.reload.status
  end

  test 'sem o módulo ligado não abre' do
    @client.update!(shopify_app_modules: [])
    get path('_data'), headers: bearer
    assert_response :forbidden
  end

  test 'chave de lançamento automático do estoque pelo app' do
    post path('_auto_stock'), headers: bearer, as: :json
    assert_equal true, response.parsed_body['auto_stock']
    get path('_data'), headers: bearer
    assert_equal true, response.parsed_body['auto_stock']
  end
end
