require_relative '../../busca_frete_test_helper'

class BuscaFrete::ProviderCredentialTest < ActiveSupport::TestCase
  test 'credenciais criptografadas' do
    cred = bf_credential(bf_client, 'frenet')
    raw = BuscaFrete::ProviderCredential.connection.select_value("SELECT credentials FROM busca_frete_provider_credentials WHERE id = #{cred.id}")
    assert_not_includes raw, 'frenet-token'
    assert_equal 'frenet-token', cred.reload['token']
  end

  test 'merge mantém segredo salvo quando o campo vem vazio' do
    cred = bf_credential(bf_client, 'correios')
    cred.merge_credentials('user' => 'novo', 'access_code' => '', 'postcard' => '0079000000', 'intruso' => 'x')
    cred.save!
    cred.reload
    assert_equal 'novo', cred['user']
    assert_equal 'codigo', cred['access_code']
    assert_nil cred['intruso']
  end

  test 'ativo exige campos obrigatórios' do
    cred = bf_client.credential_for('mandae')
    cred.enabled = true
    assert_not cred.valid?
    assert_match(/Token/, cred.errors.full_messages.to_sentence)
  end

  test 'um registro por provedor por cliente' do
    client = bf_client
    bf_credential(client, 'frenet')
    dup = client.provider_credentials.build(provider: 'frenet')
    assert_not dup.valid?
  end
end
