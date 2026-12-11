module Tiny
  # Notas fiscais pela API v3, com o OAuth da conta (Tiny::Oauth). A v2 não tem mais a inclusão por XML
  # (nota.fiscal.incluir.xml.php responde 404).
  class Notes
    BASE = 'https://api.tiny.com.br/public-api/v3'.freeze
    TIMEOUT = 600
    # Sem resposta clara: o Tiny pode ter incluído a nota.
    UNCERTAIN = [Timeout::Error, SocketError, SystemCallError, EOFError, OpenSSL::SSL::SSLError].freeze

    class Error < StandardError; end
    class Unclear < Error; end
    # A conta ainda não foi conectada à v3 (Integrações › Tiny): nada foi enviado.
    class NotConnected < Error; end

    def initialize(account)
      @account = account
    end

    # Inclui a nota de outra empresa (a filial de origem) como entrada, pelo XML autorizado. Sem estoque e sem contas:
    # o estoque entra depois, pelo botão. Devolve o id da nota de entrada.
    def import_supplier_xml(xml)
      check_connected!
      Tempfile.create(['nota', '.xml']) do |file|
        file.binmode
        file.write(with_declaration(xml))
        file.rewind
        file.define_singleton_method(:content_type) { 'text/xml' }
        response = HTTParty.post("#{BASE}/notas/xml/fornecedor", timeout: TIMEOUT, headers: { 'Authorization' => "Bearer #{token}", 'Accept' => 'application/json' },
                                                                  body: { xml: file, lancarEstoque: 'N', lancarContas: 'N' })
        id = response.parsed_response.is_a?(Hash) && response.parsed_response['idNota']
        return id.to_s if response.success? && id.present?
        raise Unclear, "Tiny v3 notas/xml/fornecedor: HTTP #{response.code} #{response.body.to_s.squish.first(150)}" if response.code >= 500 || response.success?

        raise Error, "Tiny v3: #{error_message(response)}"
      end
    rescue *UNCERTAIN, JSON::ParserError, HTTParty::Error => e
      raise Unclear, "Tiny v3 notas/xml/fornecedor: #{e.class}"
    end

    private

    DECLARATION = %(<?xml version="1.0" encoding="UTF-8"?>).freeze

    # O Tiny confere o tipo pelo conteúdo do arquivo: o XML recortado do nfeProc, sem a declaração, passa por
    # text/plain e é recusado. Tira BOM e espaços do começo e põe a declaração quando falta.
    def with_declaration(xml)
      xml = xml.to_s.dup.force_encoding('UTF-8').sub(/\A﻿?\s*/, '')
      xml.start_with?('<?xml') ? xml : "#{DECLARATION}\n#{xml}"
    end

    def error_message(response)
      body = response.parsed_response
      return "HTTP #{response.code} #{response.body.to_s.squish.first(150)}" unless body.is_a?(Hash)

      [body['mensagem'], *Array(body['detalhes']).map { |d| [d['campo'], d['mensagem']].compact.join(': ') }].compact_blank.join('; ')
    end

    def check_connected!
      raise NotConnected, "Conecte a conta #{@account.name} à API v3 do Tiny (Integrações › Tiny)." unless @account.connected?
    end

    def token
      Oauth.new(@account).access_token
    rescue Oauth::Error => e
      raise Error, "API v3 da #{@account.name}: #{e.message}"
    end
  end
end
