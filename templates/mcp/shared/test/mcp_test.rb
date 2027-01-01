require_relative "test_helper"

class MCPTest < Oba::Test
  def test_it_needs_a_login
    call_tool "/api/mcp", "list_notes"
    assert_status 401
    assert_includes response["www-authenticate"], "/.well-known/oauth-protected-resource/api/mcp"
  end

  def test_notes_are_added_and_listed
    user = create_user
    create_user.notes.create!(text: "a secret of somebody else")
    use_api_token user
    call_tool "/api/mcp", "add_note", text: "Buy milk"
    assert_equal ["Buy milk"], user.notes.pluck(:text)
    notes = call_tool("/api/mcp", "list_notes")
    assert_includes notes, "Buy milk"
    refute_includes notes, "secret"
  end
end
