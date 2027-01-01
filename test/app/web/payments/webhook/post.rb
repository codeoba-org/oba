kind :payment_webhook
access :public

paid do |user, payment|
  WEBHOOKS << [:paid, user.id, payment.id]
  raise "broken" if payment.id == "cs_broken" && WEBHOOKS.count { it.last == "cs_broken" } == 1
end

problem { |user, event| WEBHOOKS << [:problem, user.id, event.type] }
