# Lets the AI look into the notes of one user. It can only reach what this class returns.
class SearchNotes < Oba::AI::Tool
  about "Finds the user's own notes that contain a text. An empty text returns the newest notes."

  input do
    string :text, optional: true, max: 100
  end

  def initialize(user)
    @user = user
  end

  def call
    text = Note.sanitize_sql_like(input.text.to_s)
    @user.notes.where("lower(text) LIKE lower(?) ESCAPE '\\'", "%#{text}%").order(id: :desc).limit(10).pluck(:text)
  end
end
