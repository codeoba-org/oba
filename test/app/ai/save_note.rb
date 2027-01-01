class SaveNote < Oba::AI::Tool
  about "Saves a note"
  input { string :text, required: true }
  def initialize(user) = @user = user
  def call = { id: @user.notes.create!(text: input.text).id }
end
