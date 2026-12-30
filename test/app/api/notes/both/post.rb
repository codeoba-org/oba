run do
  transaction do
    current_user.notes.create!(text: "first")
    invalid :text, "Not this one"
  end
end
