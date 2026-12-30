# GET /docs, also with a search: /docs?q=login
access :public

query do
  string :q, default: "", max: 100
end

show q: :string,
     groups: [{ title: :string, docs: [{ slug: :string, title: :string }] }],
     results: [{ title: :string, page: :string, url: :string, text: :string }]

load do
  { q: query.q, groups: Doc.groups, results: Doc.search(query.q) }
end
