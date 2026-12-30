kind :stripe_webhook
access :public

paid do |user, checkout|
  WEBHOOKS << [:paid, user.id, checkout.id]
  raise "broken" if checkout.id == "cs_broken" && WEBHOOKS.count { it.last == "cs_broken" } == 1
end

problem { |user, event| WEBHOOKS << [:problem, user.id, event.type] }
