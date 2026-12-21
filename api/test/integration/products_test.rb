require "test_helper"

class ProductsTest < ActionDispatch::IntegrationTest
  setup { seed! }

  test "a manager adds a product; it shows up in meta and can be used on tickets and documents" do
    login_as manager_email
    api_post "/products", params: { product: { name: "XR-9 Akülü Zımpara", code: "XR-9" } }
    assert_response :created, response.body
    code = json.dig("product", "code")
    assert_match(/\Axr_9/, code)
    assert_equal true, json.dig("product", "custom")

    get "/api/v1/meta", headers: { "Origin" => ORIGIN }
    assert_includes json["products"].map { |p| p["code"] }, code

    api_post "/tickets", params: { ticket: { subject: "XR-9 titreşim yapıyor", description: "Zımpara çok titriyor, normal mi?", customer_id: Customer.first.id, channel: "web", product: code } }
    assert_response :created, response.body
    assert_equal "XR-9 Akülü Zımpara", json.dig("ticket", "product_name")

    api_post "/products", params: { product: { name: "XR-9 Akülü Zımpara", code: "XR-9" } }
    assert_response :bad_request

    delete "/api/v1/products/#{code}", headers: { "Origin" => ORIGIN }
    assert_response :bad_request, "a product with tickets cannot be deleted"
  end

  test "agents can list products but not add them" do
    login_as agent_email
    get "/api/v1/products", headers: { "Origin" => ORIGIN }
    assert_response :success
    assert json["products"].size >= Catalog::BUILTIN_PRODUCTS.size
    api_post "/products", params: { product: { name: "Yetkisiz Ürün" } }
    assert_response :forbidden
  end
end
