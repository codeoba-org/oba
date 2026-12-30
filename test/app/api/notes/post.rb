status 201
input { string :text, required: true }
show id: :integer
run { current_user.notes.create!(text: input.text) }
