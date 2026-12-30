input { string :text, required: true, max: 20 }

run do
  invalid(:text, "Taken") if input.text == "taken"
  current_user.notes.create!(text: input.text)
  CountJob.later(5)
  redirect "/notes", notice: "Saved"
end
