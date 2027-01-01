# It can only reach what this class returns, so it starts at the user.
class ListNotes < Oba::AI::Tool
  about "Lists the user's newest notes."

  input do
    integer :limit, default: 10, min: 1, max: 50, about: "How many notes, at most 50"
  end

  def initialize(user)
    @user = user
  end

  def call = @user.notes.order(id: :desc).limit(input.limit).map { { id: it.id, text: it.text } }
end
