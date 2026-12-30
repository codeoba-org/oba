require_relative "test_helper"

class NotesTest < Oba::Test
  def test_notes_need_a_token
    get "/api/notes"
    assert_status 401
  end

  def test_a_note_from_start_to_end
    use_api_token create_user
    post "/api/notes", { text: "Buy milk" }
    assert_status 201
    id = json[:note][:id]
    patch "/api/notes/#{id}", { text: "Buy bread" }
    get "/api/notes"
    assert_equal ["Buy bread"], json[:notes].map { it[:text] }
    delete "/api/notes/#{id}"
    assert_status 204
    get "/api/notes/#{id}"
    assert_status 404
  end

  def test_an_empty_note_is_refused
    use_api_token create_user
    post "/api/notes", { text: "" }
    assert_status 422
    assert json[:fields][:text]
  end

  def test_a_user_cannot_reach_another_users_note
    note = create_user.notes.create!(text: "private")
    use_api_token create_user
    get "/api/notes/#{note.id}"
    assert_status 404
    delete "/api/notes/#{note.id}"
    assert_status 404
  end
end
