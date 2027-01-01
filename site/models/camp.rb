# The example app on the home page: five folders, and who gets in.
class Camp
  TENTS = [
    ["/", "web/page.rb", <<~RUBY],
      access :public

      show notes: :integer

      load do
        { notes: Note.count }
      end
    RUBY
    ["/login", "web/login/page.rb", <<~RUBY],
      # Only for people who are not logged in.
      access :guest
    RUBY
    ["/notes", "web/notes/page.rb", <<~RUBY],
      # No access line, so this page needs a login.
      show notes: [:id, :text]

      load do
        { notes: current_user.notes.order(id: :desc) }
      end
    RUBY
    ["/reports", "web/reports/page.rb", <<~RUBY],
      access role: "admin"

      show signups: :integer

      load do
        { signups: User.where("created_at > ?", 7.days.ago).count }
      end
    RUBY
    ["/api/notes", "api/notes/get.rb", <<~RUBY]
      # Everything in api/ needs a token.
      show notes: [:id, :text]

      run do
        { notes: current_user.notes.limit(100) }
      end
    RUBY
  ].freeze

  HELLO = [
    ["web/hello/page.rb", "ruby", <<~RUBY],
      access :public

      show name: :string

      load do
        { name: current_user&.email || "stranger" }
      end
    RUBY
    ["web/hello/page.svelte", "svelte", <<~SVELTE]
      <script lang="ts">
        import type { PageProps } from '$oba/types'

        let { name }: PageProps<'hello'> = $props()
      </script>

      <h1>Hello, {name}</h1>
    SVELTE
  ].freeze

  # What you want, what you write, and where to read about it.
  BOX = [
    ["Login by password, email link, Google or GitHub", "login :password, :magic_link, :google, :github", "login"],
    ["An admin panel", "table User, show: [:email, :role], edit: [:role]", "admin-and-backups"],
    ["Checked forms", "string :text, required: true, max: 500", "forms"],
    ["Limits for impatient robots", "limit 5, per: 60, by: :ip", "routes#rate-limits"],
    ["Work in the background", "SendWelcome.later(user.id)", "jobs-and-email"],
    ["Work at night", 'schedule "every day at 03:00 Europe/Istanbul", CleanUp', "jobs-and-email#schedules"],
    ["Email, drawn by Svelte", 'send_mail "welcome", to: user.email, subject: "Welcome"', "jobs-and-email#email"],
    ["Pages that update themselves", 'Oba::Live.publish("notes:5", { text: "Milk" })', "live"],
    ["Files on disk, S3 or R2", "Oba.storage.put(key, input.photo)", "files"],
    ["Paying customers", "access plan: :pro", "payments"],
    ["Claude and OpenAI", "chat.ask(input.question)", "ai"],
    ["Backups every night", 'schedule "every day at 03:00 UTC", Oba::Backup::Daily', "admin-and-backups#backups"]
  ].freeze

  class << self
    def tents = TENTS.map { |url, file, code| { url:, file:, code: Code.html(code, "ruby") } }
    def hello = HELLO.map { |file, language, code| { file:, code: Code.html(code, language) } }
    def box = BOX.map { |want, code, doc| { want:, code: Code.html(code, "ruby"), doc: } }

    # The page that shows these docs, as it is on this server.
    def source = Code.html(File.read(Oba.app!.path("web/docs/_page/page.rb")), "ruby")
  end
end
