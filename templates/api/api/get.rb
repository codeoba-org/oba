# GET /api
access :public

show name: :string, description: :string

run do
  { name: site.name, description: site.description }
end
