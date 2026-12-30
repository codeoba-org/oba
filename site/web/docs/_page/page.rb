# GET /docs/forms
access :public

show title: :string, description: :string, html: :string, slug: :string,
     sections: [{ id: :string, title: :string }],
     groups: [{ title: :string, docs: [{ slug: :string, title: :string }] }]

load do
  doc = Doc.find(params.page) or not_found
  {
    title: doc.title, description: doc.description, html: doc.html,
    slug: doc.slug, sections: doc.sections, groups: Doc.groups
  }
end
