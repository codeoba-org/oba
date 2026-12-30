require_relative "lib/oba/version"

Gem::Specification.new do |s|
  s.name = "oba"
  s.version = Oba::VERSION
  s.summary = "A full stack framework for Ruby and Svelte"
  s.authors = ["Codeoba"]
  s.license = "MIT"
  s.homepage = "https://oba.codeoba.org"
  s.metadata = { "source_code_uri" => "https://github.com/codeoba-org/oba", "documentation_uri" => "https://oba.codeoba.org/docs", "rubygems_mfa_required" => "true" }
  s.files = Dir["lib/**/*", "client/**/*", "templates/**/*", "docs/*.md", "skills/**/*.md", "exe/*", "README.md", "ARCHITECTURE.md", "LICENSE"].select { File.file?(it) } +
            Dir.glob("templates/**/.[a-z]*").select { File.file?(it) }
  s.files.uniq!
  s.bindir = "exe"
  s.executables = ["oba"]
  s.required_ruby_version = ">= 3.4"

  s.add_dependency "base64", "~> 0.2"
  s.add_dependency "rack", "~> 3.2"
  s.add_dependency "rack-session", "~> 2.1"
  s.add_dependency "puma", "~> 8.0"
  s.add_dependency "zeitwerk", "~> 2.7"
  s.add_dependency "activerecord", "~> 8.1"
  s.add_dependency "bcrypt", "~> 3.1"
  s.add_dependency "mail", "~> 2.9"
  s.add_dependency "marcel", "~> 2.0"
  s.add_dependency "erubi", "~> 1.13"
  s.add_dependency "i18n", "~> 1.14"
  s.add_dependency "fugit", "~> 1.12"
  s.add_dependency "thor", "~> 1.4"
  s.add_dependency "concurrent-ruby", "~> 1.3"
  s.add_dependency "nio4r", "~> 2.7"
  s.add_dependency "minitest", ">= 5.25", "< 7"
  s.add_dependency "rack-test", "~> 2.2"
end
