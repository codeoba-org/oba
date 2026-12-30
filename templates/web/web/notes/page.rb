# GET /notes
access :user

show notes: [:id, :text, :created_at], pages: :pages

load do
  pages = paginate(current_user.notes.order(id: :desc), per: 20)
  { notes: pages.items, pages: }
end
