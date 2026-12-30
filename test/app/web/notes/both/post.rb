# Saves one note, then finds a problem.
input do
  string :stop, required: true, in: %w[invalid redirect]
end

run do
  transaction do
    current_user.notes.create!(text: "first")
    invalid :stop, "Not this one" if input.stop == "invalid"
    redirect "/notes"
  end
end
