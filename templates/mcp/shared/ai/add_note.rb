class AddNote < Oba::AI::Tool
  about "Saves a new note for the user."

  input do
    string :text, required: true, max: 500
  end

  def initialize(user)
    @user = user
  end

  def call = { id: @user.notes.create!(text: input.text).id }
end
