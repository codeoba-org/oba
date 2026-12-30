require_relative "test_helper"

class DocsTest < Oba::Test
  def test_every_file_in_docs_is_in_the_menu
    files = Dir[File.join(Gem.loaded_specs["oba"].full_gem_path, "docs/*.md")].map { File.basename(it, ".md") }
    assert_equal files.sort, (Doc.all.keys - ["architecture"]).sort
  end

  def test_every_page_opens
    Doc.all.each_key do |slug|
      get "/docs/#{slug}"
      assert_status 200
      assert_operator props[:html].length, :>, 500
      assert_operator props[:description].length, :>, 39, slug
      refute_match(/href="[^"]*\.md/, props[:html], slug)
      get "/docs/#{slug}/markdown"
      assert_status 200
    end
    get "/docs/nothing"
    assert_status 404
  end

  def test_every_link_leads_somewhere
    links = Doc.all.values.flat_map { it.html.scan(%r{href="/docs/([\w-]+)(?:#([\w-]+))?"}) } + Camp::BOX.map { it.last.split("#") }
    links.each do |slug, id|
      doc = Doc.find(slug)
      assert doc, slug
      assert_includes doc.html, %(id="#{id}"), "#{slug}##{id}" if id
    end
  end

  def test_search
    get "/docs", { q: "rate limits" }
    assert_equal "/docs/routes#rate-limits", props[:results].first[:url]
    get "/docs", { q: "MAGIC link" }
    refute_empty props[:results]
    get "/docs", { q: "xylophone" }
    assert_empty props[:results]
    get "/docs", { q: "<script>" }
    assert_status 200
  end

  def test_code_stays_text
    refute_includes Doc.find("pages").html, "<script"
  end

  def test_llms_txt_names_every_page
    text = File.read(File.expand_path("../public/llms.txt", __dir__))
    Doc.all.each_key { assert_includes text, "https://oba.codeoba.org/docs/#{it}/markdown" }
  end
end
