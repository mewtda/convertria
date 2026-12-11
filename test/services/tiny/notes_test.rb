require 'test_helper'

# Inclusão de nota de entrada pelo XML na API v3 do Tiny.
class Tiny::NotesTest < ActiveSupport::TestCase
  Response = Struct.new(:code, :parsed_response, :body) do
    def success? = code.between?(200, 299)
  end

  setup do
    client = Client.create!(name: 'FF', email: "ff-#{SecureRandom.hex(4)}@example.com")
    @account = client.tiny_accounts.create!(name: '03', cnpj: '20203489000378', app_client_id: 'id', app_client_secret: 's', access_token: 'tok',
                                            refresh_token: 'r', access_token_expires_at: 1.hour.from_now)
  end

  def import(response)
    sent = nil
    fake = lambda do |url, **options|
      raise response if response.is_a?(Class)

      file = options[:body][:xml]
      @content_type = file.content_type if file.respond_to?(:content_type)
      sent = { url:, auth: options.dig(:headers, 'Authorization'), xml: file.read, **options[:body].except(:xml) }
      response
    end
    result = HTTParty.stub(:post, fake) { Tiny::Notes.new(@account).import_supplier_xml('<nfeProc/>') }
    [result, sent]
  end

  test 'manda o XML sem estoque e sem contas e devolve o id' do
    id, sent = import(Response.new(200, { 'idNota' => 123 }, '{}'))
    assert_equal '123', id
    assert_equal({ url: 'https://api.tiny.com.br/public-api/v3/notas/xml/fornecedor', auth: 'Bearer tok',
                   xml: %(<?xml version="1.0" encoding="UTF-8"?>\n<nfeProc/>), lancarEstoque: 'N', lancarContas: 'N' }, sent)
  end

  # O Tiny confere o tipo pelo conteúdo: sem a declaração, o XML passa por text/plain e é recusado.
  test 'manda como text/xml e não repete a declaração que já existe' do
    xml = %(﻿  <?xml version="1.0" encoding="UTF-8"?><nfeProc/>)
    sent = nil
    fake = lambda do |_url, **options|
      sent = options[:body][:xml].then { |f| [f.content_type, f.read] }
      Response.new(200, { 'idNota' => 1 }, '{}')
    end
    HTTParty.stub(:post, fake) { Tiny::Notes.new(@account).import_supplier_xml(xml) }
    assert_equal ['text/xml', %(<?xml version="1.0" encoding="UTF-8"?><nfeProc/>)], sent
  end

  test 'erro de validação vira Error; erro do servidor e falta de resposta viram Unclear' do
    error = assert_raises(Tiny::Notes::Error) do
      import(Response.new(400, { 'mensagem' => 'Nota já cadastrada', 'detalhes' => [{ 'campo' => 'xml', 'mensagem' => 'duplicada' }] }, '{}'))
    end
    assert_not_kind_of Tiny::Notes::Unclear, error
    assert_equal 'Tiny v3: Nota já cadastrada; xml: duplicada', error.message

    assert_raises(Tiny::Notes::Unclear) { import(Response.new(502, nil, 'Bad gateway')) }
    assert_raises(Tiny::Notes::Unclear) { import(Net::ReadTimeout) }
  end

  test 'conta sem a API v3 conectada não chama o Tiny' do
    @account.update!(refresh_token: nil)
    error = assert_raises(Tiny::Notes::Error) { Tiny::Notes.new(@account).import_supplier_xml('<x/>') }
    assert_match 'Conecte a conta 03 à API v3', error.message
  end
end
