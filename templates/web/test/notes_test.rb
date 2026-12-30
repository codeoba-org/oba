require_relative "test_helper"

class NotesTest < Oba::Test
  def test_notes_need_a_login
    get "/notes"
    assert_redirect "/login"
  end

  def test_saving_a_note
    login create_user
    post "/notes", { text: "Buy milk" }
    assert_redirect "/notes"
    follow_redirect
    assert_equal ["Buy milk"], props[:notes].map { it[:text] }
  end

  def test_an_empty_note_is_refused
    login create_user
    post "/notes", { text: "" }
    assert_invalid :text
  end

  def test_a_user_cannot_open_another_users_note
    note = create_user.notes.create!(text: "private")
    login create_user
    get "/notes/#{note.id}"
    assert_status 404
  end
end
