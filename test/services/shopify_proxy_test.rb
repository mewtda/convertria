require 'test_helper'

class ShopifyProxyTest < ActiveSupport::TestCase
  test 'libera só uma operação da lista por chamada' do
    assert_equal 'discountCodeBasicCreate',
                 ShopifyProxy.operation_for('mutation($d: DiscountCodeBasicInput!) { discountCodeBasicCreate(basicCodeDiscount: $d) { codeDiscountNode { id } } }')
    assert_equal 'customers',
                 ShopifyProxy.operation_for('query($q: String!) { customers(first: 1, query: $q) { nodes { id email } } }')
    assert_equal 'orders',
                 ShopifyProxy.operation_for('query($q: String!) { orders(first: 5, query: $q) { nodes { id name } } } # "{ x }"')
  end

  test 'bloqueia o que não está na lista, aliases, fragments e várias operações' do
    assert_raises(ShopifyProxy::Blocked) do
      ShopifyProxy.operation_for('mutation { productDelete(input: {id: "1"}) { deletedProductId } }')
    end
    assert_raises(ShopifyProxy::Blocked) { ShopifyProxy.operation_for('{ a: customers(first: 1) { nodes { id } } }') }
    assert_raises(ShopifyProxy::Blocked) do
      ShopifyProxy.operation_for('{ customers(first: 1) { nodes { ...F } } } fragment F on Customer { id }')
    end
    assert_raises(ShopifyProxy::Blocked) do
      ShopifyProxy.operation_for('{ customers(first: 1) { nodes { id } } orders(first: 1) { nodes { id } } }')
    end
    assert_raises(ShopifyProxy::Blocked) do
      ShopifyProxy.operation_for('{ customers(first: 1) { nodes { id } } } { shop { name } }')
    end
  end
end
