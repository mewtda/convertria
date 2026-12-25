require 'resolv'

module Ses
  # Lê a política DMARC publicada no DNS do domínio (ou do domínio de cima, que vale para os subdomínios).
  # Devolve 'none', 'quarantine', 'reject', :missing (não há registro) ou :unknown (o DNS não respondeu).
  class DmarcCheck
    TIMEOUT = 2

    def initialize(domain, lookup: method(:txt_records))
      @domain = domain
      @lookup = lookup
    end

    def policy
      record = names.lazy.flat_map { |name| @lookup.call(name) }.find { |text| text.match?(/\Av=DMARC1\b/i) }
      return :missing unless record

      record[/;\s*p\s*=\s*(\w+)/i, 1]&.downcase || :missing
    rescue Resolv::ResolvError, Resolv::ResolvTimeout, SystemCallError
      :unknown
    end

    private

    def names
      labels = @domain.split('.')
      (0..(labels.size - 2)).map { |index| "_dmarc.#{labels.drop(index).join('.')}" }
    end

    def txt_records(name)
      Resolv::DNS.open do |dns|
        dns.timeouts = TIMEOUT
        dns.getresources(name, Resolv::DNS::Resource::IN::TXT).map { |record| record.strings.join }
      end
    end
  end
end
