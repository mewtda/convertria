require 'test_helper'
require_relative '../support/flow_test_helper'

class FlowsControllerTest < ActionDispatch::IntegrationTest
  include FlowTestHelper

  setup do
    Profile.find_or_create_by!(id: Profile::USER) { |p| p.name = 'User' }
    @client = flow_client
    sign_in User.create!(name: 'U', email: "u-#{SecureRandom.hex(4)}@example.com", password: 'password123',
                         password_confirmation: 'password123', profile_id: Profile::USER, client: @client)
    @template = flow_email_template(@client)
    @valid = flow_definition('s1' => { type: 'email', email_template_id: @template.id, next: nil })
  end

  def props
    JSON.parse(css_select('#flow-editor').first['data-props'])
  end

  test 'lista vazia convida a criar' do
    get flows_path
    assert_response :success
    assert_select '.clients-table__empty', /Você ainda não criou nenhum funil/
  end

  test 'lista os funis da loja e não os de outra' do
    flow_record(@client, name: 'Meu funil')
    flow_record(flow_client, name: 'Funil alheio')
    get flows_path
    assert_select 'td', /Meu funil/
    assert_select 'td', text: /Funil alheio/, count: 0
  end

  test 'cria a partir do modelo de carrinho e abre o editor' do
    assert_difference -> { @client.flows.count } do
      post flows_path, params: { preset: 'cart' }
    end
    flow = @client.flows.last
    assert_redirected_to edit_flow_path(flow)
    assert_equal 'Carrinho abandonado', flow.name
    assert_equal 7, flow.definition['steps'].size
  end

  test 'o editor recebe o funil, as opções e os endereços' do
    flow = flow_record(@client, definition: @valid)
    wa = flow_whatsapp_template(@client, label: 'Volta', copy_code_button_index: 1)
    segment = @client.segments.create!(name: 'VIP', kind: 'static')
    get edit_flow_path(flow)
    assert_response :success
    data = props
    assert_equal flow.id, data['flow']['id']
    assert_equal @valid, data['flow']['definition']
    assert_includes data['options']['email_templates'], { 'id' => @template.id, 'name' => 'Lembrete' }
    assert_includes data['options']['whatsapp_templates'],
                    { 'id' => wa.id, 'label' => 'Volta', 'approved' => true, 'copy_code' => true, 'cart_link' => false }
    assert_includes data['options']['segments'].map { |s| s['id'] }, segment.id
    assert_equal flow_path(flow), data['urls']['update']
    assert_equal activate_flow_path(flow), data['urls']['activate']
  end

  test 'salva o rascunho com passos incompletos' do
    flow = flow_record(@client)
    definition = flow_definition('s1' => { type: 'email', next: nil })
    patch flow_path(flow), params: { flow: { name: 'Novo nome', definition:, trigger_config: { wait_minutes: 30 } } }, as: :json
    assert_response :success
    flow.reload
    assert_equal ['Novo nome', definition, 30], [flow.name, flow.definition, flow.wait_minutes]
  end

  test 'não salva árvore quebrada' do
    flow = flow_record(@client)
    patch flow_path(flow), params: { flow: { definition: flow_definition('s1' => { type: 'email', next: 's9' }) } }, as: :json
    assert_response :unprocessable_entity
    assert_includes response.parsed_body['errors'].map { |e| e['message'] }, 'Um passo aponta para outro que não existe'
  end

  test 'funil ativo só salva pronto para enviar, com o erro no passo' do
    flow = flow_record(@client, definition: @valid)
    flow.activate!
    patch flow_path(flow), params: { flow: { definition: flow_definition('s1' => { type: 'email', next: nil }) } }, as: :json
    assert_response :unprocessable_entity
    assert_includes response.parsed_body['errors'], { 'step_id' => 's1', 'message' => 'Escolha o modelo de e-mail' }
    assert_equal @valid, flow.reload.definition
  end

  test 'ligar com erros devolve os passos com problema' do
    flow = flow_record(@client, definition: flow_definition('s1' => { type: 'email', next: nil }))
    post activate_flow_path(flow), as: :json
    assert_response :unprocessable_entity
    assert_equal 's1', response.parsed_body['errors'].first['step_id']
    assert flow.reload.draft?
  end

  test 'liga, pausa, duplica e exclui' do
    flow = flow_record(@client, definition: @valid)
    post activate_flow_path(flow), as: :json
    assert_response :success
    assert flow.reload.live?

    post pause_flow_path(flow)
    assert_redirected_to flows_path
    assert flow.reload.paused?

    assert_difference -> { @client.flows.count } do
      post duplicate_flow_path(flow)
    end
    assert_redirected_to edit_flow_path(@client.flows.last)

    assert_difference -> { @client.flows.count }, -1 do
      delete flow_path(flow)
    end
  end

  test 'funil de outra loja não abre' do
    other = flow_record(flow_client)
    get edit_flow_path(other)
    assert_response :not_found
  end

  test 'lista as pessoas no funil' do
    flow = flow_record(@client, definition: @valid)
    flow.runs.create!(client: @client, email: 'ana@example.com', name: 'Ana Souza', entered_at: Time.current,
                      current_step_id: 's1')
    get runs_flow_path(flow)
    assert_response :success
    assert_select 'td', /Ana Souza/
  end

  test 'lista as pessoas em JSON para o painel do editor, com busca, filtro e contagem' do
    flow = flow_record(@client, definition: @valid)
    ana = flow.runs.create!(client: @client, email: 'ana@example.com', name: 'Ana Souza', phone: '5511999990000',
                            entered_at: 1.hour.ago, current_step_id: 's1', next_run_at: 1.day.from_now)
    ana.deliveries.create!(flow:, client: @client, step_id: 's0', channel: 'email', status: 'sent')
    flow.runs.create!(client: @client, email: 'bia@example.com', name: 'Bia Lima', entered_at: 2.hours.ago,
                      status: 'exited', exit_reason: 'Comprou', finished_at: Time.current)

    get runs_flow_path(flow, format: :json)
    assert_response :success
    body = response.parsed_body
    assert_equal({ 'all' => 2, 'active' => 1, 'completed' => 0, 'exited' => 1 }, body['counts'])
    assert_equal ['Ana Souza', 'Bia Lima'], body['runs'].pluck('name')
    first = body['runs'].first
    assert_equal 's1', first['step_id']
    assert_equal 'No funil', first['status_label']
    assert_equal 1, first['sent']
    assert first['step_label'].present?
    assert_nil body['next_page']

    get runs_flow_path(flow, format: :json, status: 'exited')
    assert_equal ['Bia Lima'], response.parsed_body['runs'].pluck('name')
    assert_equal 'Comprou', response.parsed_body['runs'].first['exit_reason']

    get runs_flow_path(flow, format: :json, q: 'ANA@exa')
    assert_equal ['Ana Souza'], response.parsed_body['runs'].pluck('name')
  end

  test 'o editor recebe o endereço da lista de pessoas em JSON' do
    flow = flow_record(@client, definition: @valid)
    get edit_flow_path(flow)
    props = JSON.parse(css_select('#flow-editor').first['data-props'])
    assert_equal runs_flow_path(flow, format: :json), props['urls']['runs_json']
  end

  test 'avisa quando a recuperação de carrinho antiga também está ligada' do
    flow = flow_record(@client, definition: @valid)
    flow.activate!
    @client.automations.create!(name: 'Rec', kind: 'cart_recovery', active: false, start_date: Date.current,
                                no_end_date: true, send_delay_minutes: 60).update_columns(active: true)
    get flows_path
    assert_select '.flows-warning', /recuperação de carrinho/
  end
end
