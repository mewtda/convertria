require 'test_helper'

module Ses
  class DomainIdentityServiceTest < ActiveSupport::TestCase
    DkimAttributes = Struct.new(:tokens, :status)
    CreateResponse = Struct.new(:dkim_attributes)
    GetResponse = Struct.new(:verified_for_sending_status, :dkim_attributes, :mail_from_attributes)
    MailFrom = Struct.new(:mail_from_domain)

    class FakeSesClient
      attr_reader :create_email_identity_args, :get_email_identity_args, :mail_from_args

      def initialize(tokens: %w[tok1 tok2 tok3], verified: false, mail_from: nil, mail_from_error: nil)
        @mail_from = mail_from
        @mail_from_error = mail_from_error
        @tokens = tokens
        @verified = verified
      end

      def create_email_identity(args)
        @create_email_identity_args = args
        CreateResponse.new(DkimAttributes.new(@tokens, 'PENDING'))
      end

      def get_email_identity(args)
        @get_email_identity_args = args
        GetResponse.new(@verified, DkimAttributes.new(@tokens, 'PENDING'), MailFrom.new(@mail_from))
      end

      def put_email_identity_mail_from_attributes(args)
        raise @mail_from_error if @mail_from_error

        @mail_from_args = args
      end
    end

    def build_client
      Client.create!(name: 'Loja Teste', email: "loja-#{SecureRandom.hex(4)}@example.com",
                     email_sending_domain: 'loja.com.br')
    end

    test 'register! stores the dkim tokens and marks status as pending' do
      client = build_client
      fake_ses = FakeSesClient.new(tokens: %w[abc def ghi])

      DomainIdentityService.new(client, ses: fake_ses).register!('loja.com.br')

      client.reload
      assert_equal %w[abc def ghi], client.ses_dkim_tokens
      assert_equal 'pending', client.ses_verification_status
      assert_equal({ email_identity: 'loja.com.br' }, fake_ses.create_email_identity_args)
    end

    test 'refresh_status! marks the client as verified when SES confirms it' do
      client = build_client
      client.update!(ses_dkim_tokens: %w[abc def ghi], ses_verification_status: 'pending')
      fake_ses = FakeSesClient.new(verified: true)

      result = DomainIdentityService.new(client, ses: fake_ses).refresh_status!

      assert_equal 'verified', result
      client.reload
      assert_equal 'verified', client.ses_verification_status
      assert client.ses_verified_at.present?
    end

    test 'refresh_status! keeps the client as pending when SES has not verified it yet' do
      client = build_client
      client.update!(ses_dkim_tokens: %w[abc def ghi], ses_verification_status: 'pending')
      fake_ses = FakeSesClient.new(verified: false)

      result = DomainIdentityService.new(client, ses: fake_ses).refresh_status!

      assert_equal 'pending', result
      client.reload
      assert_equal 'pending', client.ses_verification_status
      assert_nil client.ses_verified_at
    end

    test 'register! asks SES for a MAIL FROM on the domain, falling back while DNS is missing' do
      fake_ses = FakeSesClient.new

      DomainIdentityService.new(build_client, ses: fake_ses).register!('loja.com.br')

      assert_equal({ email_identity: 'loja.com.br', mail_from_domain: 'envio.loja.com.br',
                     behavior_on_mx_failure: 'USE_DEFAULT_VALUE' }, fake_ses.mail_from_args)
    end

    test 'refresh_status! sets MAIL FROM on old domains and keeps one that already exists' do
      old = FakeSesClient.new(verified: true)
      DomainIdentityService.new(build_client, ses: old).refresh_status!
      assert_equal 'envio.loja.com.br', old.mail_from_args[:mail_from_domain]

      configured = FakeSesClient.new(verified: true, mail_from: 'bounce.loja.com.br')
      DomainIdentityService.new(build_client, ses: configured).refresh_status!
      assert_nil configured.mail_from_args
    end

    test 'a missing AWS permission for MAIL FROM does not stop the verification' do
      denied = Aws::SESV2::Errors::AccessDeniedException.new(nil, 'denied')

      assert_equal 'verified', DomainIdentityService.new(build_client, ses: FakeSesClient.new(verified: true, mail_from_error: denied)).refresh_status!
    end
  end
end
