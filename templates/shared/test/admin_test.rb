require_relative "test_helper"

class AdminTest < Oba::Test
  def test_only_admins_can_open_the_panel
    visit "/admin"
    assert_status 303
    login create_user
    visit "/admin"
    assert_status 403
    login create_user(role: "admin")
    assert_includes visit("/admin"), "Overview"
    assert_includes visit("/admin/users"), "@example.com"
  end
end
