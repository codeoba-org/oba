require "cgi"
require "kramdown"
require "kramdown-parser-gfm"

# A page of the docs. The files come with the oba gem, so the site always shows the docs of the version it runs on.
class Doc
  GROUPS = {
    "Start" => %w[overview start commands editor],
    "Build" => %w[routes pages forms login database jobs-and-email files],
    "Add" => %w[api live payments ai mcp languages seo admin-and-backups],
    "Run" => %w[testing problems settings deploy],
    "More" => %w[agents architecture]
  }.freeze

  class << self
    def all = Oba.development? ? load_all : @all ||= load_all
    def find(slug) = all[slug]

    # For the menu.
    def groups = GROUPS.map { |title, slugs| { title:, docs: slugs.map { { slug: it, title: find(it).title } } } }

    # The sections that contain every word, the best ones first.
    def search(text)
      words = text.downcase.scan(/[[:alnum:]_]+/).first(8)
      return [] if words.empty?
      found = all.values.flat_map(&:parts).filter_map { |part| (points = part.points(words)) && [part, points] }
      found.sort_by { |_, points| -points }.first(20).map { |part, _| part.to_h(words) }
    end

    private

    def folder = Gem.loaded_specs.fetch("oba").full_gem_path

    def load_all
      GROUPS.values.flatten.to_h do |slug|
        file = slug == "architecture" ? "ARCHITECTURE.md" : "docs/#{slug}.md"
        [slug, new(slug, File.read(File.join(folder, file)))]
      end
    end
  end

  attr_reader :slug, :markdown

  def initialize(slug, markdown)
    @slug = slug
    @markdown = markdown
  end

  def title = @title ||= markdown[/\A# (.+)$/, 1].sub(/\Aoba architecture\z/, "Architecture")

  # The first sentence, for search engines.
  def description
    text = markdown.sub(/\A# .+\n/, "").gsub(/^```.*?^```/m, "").split(/\n{2,}/).map(&:strip).find { it.match?(/\A[A-Z`]/) && it.length > 40 }
    plain(text.to_s)[/\A.{40,}?[.:](?=\s|\z)/m].to_s.sub(/:\z/, ".")
  end

  def html
    @html ||= begin
      body = links(markdown.sub(/\A# .+\n/, ""))
      page = Kramdown::Document.new(body, input: "GFM", hard_wrap: false, syntax_highlighter: nil, smart_quotes: "apos,apos,quot,quot").to_html
      page.gsub(%r{<pre><code(?: class="language-(\w+)")?>(.*?)</code></pre>}m) { Code.figure(CGI.unescapeHTML($2), $1 || "text") }
        .gsub("<table>", '<div class="table" tabindex="0"><table>').gsub("</table>", "</table></div>")
    end
  end

  # The titles inside this page: [{ id:, title: }]
  def sections = html.scan(%r{<h2 id="([^"]+)">(.*?)</h2>}m).map { |id, title| { id:, title: CGI.unescapeHTML(title.gsub(/<[^>]+>/, "")) } }

  def parts
    @parts ||= begin
      ids = html.scan(/<h[2-4] id="([^"]+)">/).flatten
      # Lines that start with # inside code are comments, not titles.
      inside = false
      texts = markdown.lines.slice_before { |line| inside = !inside if line.start_with?("```"); !inside && line.match?(/\A\#{2,4} /) }.map(&:join)
      texts.each_with_index.map { |text, i| Part.new(self, i.zero? ? nil : ids[i - 1], text) }
    end
  end

  def plain(text) = text.gsub(/\[([^\]]+)\]\([^)]+\)/, '\1').gsub(/[*`<>]|^\s*[-|]+/, " ").tr("|", " ").squeeze(" \n").tr("\n", " ").strip

  # A title and the text below it.
  Part = Struct.new(:doc, :id, :text) do
    def title = id ? text.lines.first.delete_prefix("#").gsub(/\A#+|`/, "").strip : doc.title
    def body = @body ||= doc.plain(text.lines.drop(1).join.gsub(/^```\w*$/, ""))

    # Nil if a word is missing. A word in the title counts more than one in the text.
    def points(words)
      here = title.downcase
      below = body.downcase
      page = doc.title.downcase
      counts = words.map { |word| (here.include?(word) ? 12 : 0) + (page.include?(word) ? 5 : 0) + [below.scan(word).size, 4].min }
      return if counts.any?(&:zero?)
      doc.slug == "architecture" ? counts.sum / 3.0 : counts.sum # people look for how, and rarely for why
    end

    def to_h(words)
      from = words.filter_map { body.downcase.index(it) }.min || 0
      from = body.rindex(" ", [from - 50, 0].max).to_i if from > 50
      { title:, page: doc.title, url: "/docs/#{doc.slug}#{"##{id}" if id}", text: "#{"… " if from > 50}#{body[from, 170].to_s.strip}#{" …" if body.length > from + 170}" }
    end
  end

  private

  # The files link to each other by name. Links to oba's source stay as text.
  def links(text)
    text.gsub(/\]\(([\w-]+)\.md(#[\w-]+)?\)/, '](/docs/\1\2)')
      .gsub("](../ARCHITECTURE.md)", "](/docs/architecture)")
      .gsub(%r{\[([^\]]+)\]\(\.\./[^)]+\)}, '`\1`')
  end
end
