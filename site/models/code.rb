require "rouge"

# Colors code on the server, so the browser needs no program for it.
class Code
  FILE = %r{\A(?:#|//|<!--) ((?:web|api|models|jobs|mail|ai|migrations|test|locales)/\S+)(?: -->)?\n}

  def self.html(text, language)
    lexer = Rouge::Lexer.find(language) || Rouge::Lexers::PlainText
    Rouge::Formatters::HTML.new.format(lexer.lex(text.chomp))
  end

  # A block for the docs. A first line that names a file becomes its title.
  def self.figure(text, language)
    file = text[FILE, 1]
    code = html(file ? text.sub(FILE, "") : text, language)
    title = file ? "<span>#{Rack::Utils.escape_html(file)}</span>" : ""
    %(<figure class="code#{" named" if file}"><figcaption>#{title}<button type="button" data-copy>Copy</button></figcaption><pre tabindex="0"><code>#{code}</code></pre></figure>)
  end
end
