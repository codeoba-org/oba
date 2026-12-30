# GET /api/notes?page=2
show notes: [:id, :text, :created_at], pages: :pages

run do
  pages = paginate(current_user.notes.order(id: :desc), per: 20)
  { notes: pages.items, pages: }
end
