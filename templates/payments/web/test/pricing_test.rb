require_relative "test_helper"

class PricingTest < Oba::Test
  def test_everybody_sees_the_prices
    get "/pricing"
    assert_status 200
    refute props[:subscribed]
  end

  def test_the_webhook_needs_a_signature
    post "/payments/webhook", { id: "evt_1" }
    assert_status 400
  end
end
