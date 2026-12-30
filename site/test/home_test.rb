require_relative "test_helper"

class HomeTest < Oba::Test
  def test_everyone_can_open_the_home_page
    get "/"
    assert_status 200
  end
end
