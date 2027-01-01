require_relative "test_helper"

class HomeTest < Oba::Test
  def test_everyone_can_open_the_home_page
    get "/"
    assert_status 200
  end

  def test_the_header_shows_the_stars
    Oba.cache.delete(CountStars::KEY)
    get "/"
    assert_nil props[:shared][:stars]
    Oba.cache.set(CountStars::KEY, 1234)
    get "/"
    assert_equal 1234, props[:shared][:stars]
  end
end
