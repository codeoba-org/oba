kind :mcp
limit 3, per: 60, by: :user
about "Notes for tests"
tools { [FindNotes.new(current_user), SaveNote.new(current_user)] }
