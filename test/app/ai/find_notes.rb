class FindNotes < Oba::AI::Tool
  about "Finds notes"
  input { string :text, required: true, max: 20 }
  def initialize(user) = @user = user
  def call = @user.notes.where("text LIKE ?", "%#{input.text}%").pluck(:text)
end
