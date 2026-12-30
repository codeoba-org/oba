# POST /notes
access :user

input do
  string :text, required: true, max: 500
end

run do
  current_user.notes.create!(text: input.text)
  redirect "/notes", notice: "Note saved"
end
