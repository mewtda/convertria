# Admin API da loja para apps de fora (ex.: o portal de assinaturas da Mushin), pelo token do app ConvertriaCRM
# da loja. Corpo: { "query": "...", "variables": { ... }, "api_version": "2026-10" }. A resposta é a da Shopify.
class Integrations::ShopifyController < IntegrationController
  def graphql
    payload = JSON.parse(request.raw_post.presence || '{}')
    if payload['query'].blank?
      return render(json: { errors: [{ message: 'Faltando: query' }] },
                    status: :unprocessable_entity)
    end

    status, body = ShopifyProxy.new(current_integration.client, integration: current_integration)
                               .call(query: payload['query'], variables: payload['variables'] || {}, api_version: payload['api_version'])
    render json: body, status:
  rescue JSON::ParserError
    render json: { errors: [{ message: 'JSON inválido' }] }, status: :bad_request
  end
end
