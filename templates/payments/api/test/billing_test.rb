require_relative "test_helper"

class BillingTest < Oba::Test
  def test_a_new_user_has_no_plan
    use_api_token create_user
    get "/api/billing"
    assert_status 200
    assert_nil json[:plan]
  end

  def test_paying_needs_a_token
    post "/api/billing/checkout", { plan: "pro" }
    assert_status 401
  end

  def test_the_webhook_needs_a_signature
    post "/api/payments/webhook", { id: "evt_1" }
    assert_status 400
  end
end
