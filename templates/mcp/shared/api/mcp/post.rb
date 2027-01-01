# An MCP server at /api/mcp. Programs with an AI, such as Claude Code, use these tools as the user who connected them.
kind :mcp
oauth true # people connect a program by logging in with the browser
access :user
limit 120, per: 60, by: :user

about "Reads and adds the user's notes."

tools do
  [ListNotes.new(current_user), AddNote.new(current_user)]
end
