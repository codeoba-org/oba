require "oba"

Oba.app do
  describe name: "Test App", description: "An app for tests"
  login :password, :magic_link, :google, :github
  schedule "every day at 03:00 UTC", CountJob, 1
  search_engines true
  payments :stripe, plans: { pro: { month: "price_month", year: "price_year" }, team: "price_team" }

  admin at: "/admin" do
    table User, show: [:email, :role], edit: [:email, :role], search: [:email]
    table Note, show: [:id, :text, :user_id], edit: [:text], search: [:text]
  end
end
