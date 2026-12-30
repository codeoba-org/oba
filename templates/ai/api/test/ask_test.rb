require_relative "test_helper"

class AskTest < Oba::Test
  def test_the_answer_needs_a_token
    post "/api/ask", { question: "Hello" }
    assert_status 401
  end

  def test_the_tool_only_finds_own_notes
    user = create_user
    user.notes.create!(text: "buy milk")
    create_user.notes.create!(text: "a secret of somebody else")
    assert_equal ["buy milk"], SearchNotes.new(user).run(SearchNotes.input.parse({ "text" => "" }).first)
  end
end
