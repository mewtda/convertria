require 'test_helper'

class Tiny::SalesTest < ActiveSupport::TestCase
  BASE = Tiny::Sales::BASE

  setup do
    client = Client.create!(name: 'FernandaFarah', email: "f-#{SecureRandom.hex(4)}@example.com")
    account = client.tiny_accounts.create!(name: '02', cnpj: '20203489000297', access_token: 'tok', refresh_token: 'r', access_token_expires_at: 1.hour.from_now)
    @sales = Tiny::Sales.new(account, throttle: 0)
  end

  def json(body, status: 200) = { status:, body: body.to_json, headers: { 'Content-Type' => 'application/json' } }

  test 'junta as páginas e manda o token' do
    page = ->(offset) { { dataInicial: '2026-12-30', limit: 100, offset: } }
    stub_request(:get, "#{BASE}/pedidos").with(query: page.call(0), headers: { 'Authorization' => 'Bearer tok' }).to_return(json({ itens: Array.new(100) { |i| { id: i } } }))
    stub_request(:get, "#{BASE}/pedidos").with(query: page.call(100)).to_return(json({ itens: [{ id: 100 }] }))
    assert_equal 101, @sales.orders(since: Date.new(2026, 12, 30)).size
  end

  test 'escrita: 204 vale, 400 traz o motivo, 500 e queda são resposta sem clareza' do
    url = "#{BASE}/pedidos/5/situacao"
    stub = stub_request(:put, url).with(body: { situacao: 2 }.to_json).to_return(status: 204)
    assert_equal({}, @sales.set_situation('5', 2))
    assert_requested stub

    stub_request(:put, url).to_return(json({ mensagem: 'Inválido', detalhes: [{ campo: 'situacao', mensagem: 'não pode' }] }, status: 400))
    error = assert_raises(Tiny::Sales::Error) { @sales.set_situation(5, 2) }
    assert_match 'Inválido situacao: não pode', error.message
    assert_not_kind_of Tiny::Sales::Unclear, error

    stub_request(:put, url).to_return(status: 502, body: '<html>')
    assert_raises(Tiny::Sales::Unclear) { @sales.set_situation(5, 2) }
    stub_request(:put, url).to_timeout
    assert_raises(Tiny::Sales::Unclear) { @sales.set_situation(5, 2) }
  end

  test 'limite de chamadas: tenta de novo' do
    stub_request(:post, "#{BASE}/pedidos").to_return(json({}, status: 429), json({ id: 7, numeroPedido: '8' }))
    assert_equal 7, @sales.create_order({ situacao: 3 })['id']
  end
end
