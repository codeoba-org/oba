module RubyLsp
  module Oba
    # Every word that oba adds to an app's files, for suggestions in the editor.
    #   name: ["what is inserted", "what it does"]
    # In the inserted text, $0 is where the cursor lands, and ${1:text} is a part to fill in.
    # test/editor_test.rb fails when a word here doesn't exist in oba, or the other way around.
    module Words
      # At the top of a page, form, or API file.
      ROUTE = {
        access: ["access :${1|user,public,guest,verified,recent|}", <<~TEXT],
          Who can open this route. Without it, pages need a login and the API needs a token.

          ```ruby
          access :public          # everybody
          access :guest           # only people who aren't logged in
          access :verified        # the email is verified
          access :recent          # typed their password in the last 15 minutes
          access role: :admin
          access plan: :pro       # pays for this plan
          ```
        TEXT
        limit: ["limit ${1:10}, per: ${2:60}, by: :${3|ip,user|}", <<~TEXT],
          At most this many calls in a number of seconds. `by:` is `:ip`, `:user`, or the name of an input field.

          ```ruby
          limit 5, per: 60, by: :ip
          ```
        TEXT
        params: ["params do\n  ${1:integer} :${2:id}\nend", <<~TEXT],
          The parts of the address that come from folders such as `_id`. A value of the wrong type answers 404.

          ```ruby
          params do
            integer :id
          end
          ```
        TEXT
        query: ["query do\n  ${1:string} :${2:search}\nend", <<~TEXT],
          What may stand behind the `?` in the address.

          ```ruby
          query do
            string :search, max: 100
          end
          ```
        TEXT
        kind: ["kind :${1|stream,raw,live,socket,mcp,payment_webhook|}", <<~TEXT]
          A route that isn't a usual page, form or JSON answer.

          - `:stream` sends an answer piece by piece
          - `:raw` gives full control, for webhooks and downloads
          - `:live` sends updates to the browser
          - `:socket` is a WebSocket
          - `:mcp` offers tools to programs such as Claude Code
          - `:payment_webhook` receives the messages of the payment provider
        TEXT
      }.freeze

      INPUT = {
        input: ["input do\n  ${1:string} :${2:name}, required: true\nend", <<~TEXT]
          What the route accepts. Everything else is dropped, and wrong values are refused before `run`.

          ```ruby
          input do
            string :text, required: true, max: 500
          end
          ```
        TEXT
      }.freeze

      RUN = { run: ["run do\n  $0\nend", "The code that runs for each request, after `access`, `limit` and `input` are checked."] }.freeze

      SHOW = {
        show: ["show $0", <<~TEXT],
          Everything the browser gets. Nothing else is sent.

          ```ruby
          show notes: [:id, :text],     # a list of Note
               note: [:id, :text],      # one Note
               count: :integer,
               about: :string?,         # may be nil
               pages: :pages            # from paginate
          ```
        TEXT
        many: ["many(${1:Note}, :${2:id})", "In a `show` line: a list of records, when the name isn't the model's name. `latest: many(Post, :id, :title)`"],
        one: ["one(${1:Note}, :${2:id})", "In a `show` line: one record. `owner: one(User, :email, optional: true)`"]
      }.freeze

      LOAD = { load: ["load do\n  { $0 }\nend", "Returns the data for the Svelte page, as a hash with the names from `show`."] }.freeze
      PAGE = { search: ["search false", "Keeps a public page out of the sitemap and search results."] }.freeze
      STATUS = { status: ["status ${1:201}", "The status of a successful answer. Without it, 200."] }.freeze
      LISTEN = { listen: ["listen { \"${1:notes}:\#{current_user.id}\" }", "The channel to listen to, or a list of channels. Send to it with `Oba::Live.publish`."] }.freeze
      RECEIVE = { receive: ["receive do |data|\n  $0\nend", "Runs for every message from the browser."] }.freeze
      MCP = {
        about: ["about \"$1\"", "Tells the AI what this server is for."],
        oauth: ["oauth true", "Lets people connect a program by logging in with the browser. Needs the tables from `oba add mcp`."],
        tools: ["tools do\n  [${1:AddNote}.new(current_user)]\nend", "The tools from `ai/` that this server offers, as a list."]
      }.freeze
      PAYMENTS = {
        paid: ["paid do |user, payment|\n  $0\nend", "A one-time payment arrived. Runs in a transaction, once per payment."],
        problem: ["problem do |user, event|\n  $0\nend", "A refund, a dispute or a fraud warning."]
      }.freeze

      # Inside `run do`, `load do` and jobs.
      HELPERS = {
        send_mail: ["send_mail \"${1:welcome}\", to: ${2:user.email}, subject: \"${3:Hello}\"", <<~TEXT],
          Sends `mail/welcome.svelte`. Other options become its props. Use `text: "..."` instead of a name for plain text.

          ```ruby
          send_mail "welcome", to: user.email, subject: "Welcome", name: user.name
          ```
        TEXT
        transaction: ["transaction do\n  $0\nend", "Saves everything in the block, or nothing if something fails."],
        sql: ["sql(\"$1\")", "Your own SQL. Returns hashes: `sql(\"SELECT count(*) AS total FROM notes WHERE user_id = ?\", 5)`"],
        url: ["url(\"/$1\")", "The full address of a page, for emails: `url(\"/notes\")`"],
        site: ["site", "The site's `name`, `description`, `url` and `locale`."],
        t: ["t(\"$1\")", "A text from `locales/`, in the visitor's language."]
      }.freeze

      VISITOR = {
        current_user: ["current_user", "The logged-in user, or nil. In the API, the owner of the token."],
        session: ["session", "Data that is kept for this visitor, in an encrypted cookie. Use text as keys: `session[\"cart\"]`"]
      }.freeze

      REQUEST = {
        params: ["params", "The parts of the address: `params.id` for a folder named `_id`."],
        query: ["query", "What stands behind the `?` in the address, from the `query do` block."],
        request: ["request", "The whole request, for headers and the raw body."],
        not_found: ["not_found", "Stops and answers 404."],
        forbidden: ["forbidden", "Stops and answers 403."],
        header: ["header \"${1:cache-control}\", \"$2\"", "Sets a header of the answer."],
        paginate: ["paginate(${1:records}, per: ${2:20})", "Splits a long list into pages. The page number comes from `?page=2`."],
        login: ["login(${1:user})", "Logs this user in."],
        logout: ["logout", "Logs the visitor out."]
      }.freeze

      REDIRECT = {
        redirect: ["redirect \"/$1\"", <<~TEXT],
          Stops and sends the browser to another page.

          ```ruby
          redirect "/notes", notice: "Note saved"
          redirect "https://example.com", away: true
          ```
        TEXT
        return_path: ["return_path", "Where to go after login: the page the visitor wanted, or the given one."]
      }.freeze

      SENT = {
        input: ["input", "What was sent, checked by the `input do` block: `input.text`"],
        invalid: ["invalid :${1:field}, \"${2:message}\"", "Stops and shows a message beside one field."]
      }.freeze

      ENDPOINT = {
        text: ["text \"${1:ok}\"", "Answers with plain text. Other options: `status: 200`, `type: \"text/plain\"`"],
        download: ["download ${1:body}, name: \"${2:notes.txt}\"", "Answers with a file that the browser saves."],
        event_stream: ["event_stream do |send|\n  $0\nend", <<~TEXT]
          Sends pieces of an answer while it is being made.

          ```ruby
          event_stream do |send|
            send.({ text: "Hello" })
            send.({ finish: "complete" })
          end
          ```
        TEXT
      }.freeze

      SOCKET = {
        publish: ["publish(\"${1:room}\", { $2 })", "Sends to everybody who listens to the channel."],
        send_message: ["send_message({ $1 })", "Sends to this browser only."]
      }.freeze

      # Inside `input do`, `params do`, `query do` and `settings do`.
      FIELDS = {
        string: ["string :${1:name}", "Text. Options: `required`, `optional`, `default`, `min` and `max` letters, `in: %w[a b]`, `format: /.../`"],
        integer: ["integer :${1:count}", "A whole number. Options: `required`, `optional`, `default`, `min`, `max`, `in`"],
        float: ["float :${1:price}", "A number such as 1.5. Options: `required`, `optional`, `default`, `min`, `max`"],
        boolean: ["boolean :${1:done}", "Yes or no. A checkbox that isn't checked is false."],
        date: ["date :${1:day}", "A date, such as 2026-05-31."],
        time: ["time :${1:starts_at}", "A date with a time. Without a zone, it is read as UTC."],
        file: ["file :${1:photo}, max_size: \"${2:5 MB}\", types: %w[${3:image/png image/jpeg}]", "An uploaded file. Options: `required`, `max_size` (1 MB without it), `types`. The type comes from the content."],
        object: ["object :${1:address} do\n  $0\nend", "Fields inside a field."],
        list: ["list :${1:tags}, of: :${2:string}", "Several values. With a block, a list of objects. `min` and `max` count the entries."]
      }.freeze

      APP = {
        describe: ["describe name: \"$1\", description: \"$2\"", "The site's name and description, for page tags and emails. `locale: :en` is the language."],
        login: ["login :${1|password,magic_link,google,github|}", "The ways to log in: `:password`, `:magic_link`, `:google` and `:github`. Other services need an adapter: `okta: Oba::Login::OpenID.new(...)`"],
        settings: ["settings do\n  string :${1:api_key}, required: true\nend", "Your own settings, from environment variables: `string :api_key` reads `API_KEY`, and `Oba.settings.api_key` returns it."],
        middleware: ["middleware do\n  $0\nend", "The middleware, in order. The first one runs first."],
        use: ["use ${1:Oba::Middleware::CORS}", "Adds one middleware. Belongs inside `middleware do`."],
        admin: ["admin at: \"/admin\" do\n  $0\nend", "The admin panel. List the tables inside with `table`."],
        schedule: ["schedule \"${1:every day at 03:00 UTC}\", ${2:CleanUp}", "Runs a job again and again."],
        payments: ["payments :${1|stripe,polar|}, plans: { ${2:pro}: \"${3:price_123}\" }", "Who takes the money, and the plans with their prices there. `pricing: \"/pricing\"` is the page for people without a plan."],
        mount: ["mount \"/${1:queue}\", ${2:RackApp}", "Puts another Rack app at a path. oba can't check who opens it."],
        trust_proxies: ["trust_proxies \"${1:127.0.0.1}\"", "Addresses of proxies, such as nginx, that say who the visitor is."],
        ssr: ["ssr ${1|true,false|}", "Whether Node renders pages on the server."],
        search_engines: ["search_engines ${1|true,false|}", "Whether search engines may show this site. Only has an effect online."]
      }.freeze

      ADMIN = { table: ["table ${1:Note}, show: [:${2:text}], edit: [], search: []", "One table in the admin panel, with the columns to show, edit and search."] }.freeze
      JOB = { retries: ["retries ${1:3}", "How often a failed job is tried again. Without it, 10 times."] }.freeze
      TOOL = { about: ["about \"$1\"", "Tells the AI what this tool does and when to use it."] }.freeze

      TEST = {
        get: ["get \"/$1\"", "Opens a page or an API address. Then look at `props` or `json`."],
        post: ["post \"/$1\", { $2 }", "Sends a form or JSON."],
        put: ["put \"/$1\", { $2 }", "Sends a PUT request."],
        patch: ["patch \"/$1\", { $2 }", "Sends a PATCH request."],
        delete: ["delete \"/$1\"", "Sends a DELETE request."],
        visit: ["visit \"/$1\"", "Opens a page the way a first visit does, and returns the HTML."],
        follow_redirect: ["follow_redirect", "Opens the page that the last answer pointed to."],
        upload: ["upload(\"${1:test/photo.png}\")", "A file to send with `post`."],
        create_user: ["create_user", "Makes a user with a verified email. Options: `email`, `password` and your own columns."],
        login: ["login ${1:create_user}", "Logs in for the next requests, and returns the user."],
        logout: ["logout", "The next requests have no login."],
        use_api_token: ["use_api_token ${1:create_user}", "Sends an API token of this user with the next requests."],
        use_token: ["use_token ${1:token}", "Sends this API token with the next requests."],
        ai_answers: ["ai_answers \"$1\"", "The next answers of the AI. Tests never call a real one."],
        call_tool: ["call_tool(\"/api/${1:mcp}\", \"${2:add_note}\", ${3:text}: \"$4\")", "Calls a tool of an MCP server, and returns the text that the AI gets."],
        response: ["response", "The last answer: `status`, `body` and headers."],
        json: ["json", "The last answer as a hash: `json[:notes]`"],
        props: ["props", "What the Svelte page received: `props[:notes]`"],
        flash: ["flash", "The message from a redirect: `flash[:notice]`"],
        emails: ["emails", "The emails that were sent."],
        jobs: ["jobs", "The jobs that are waiting."],
        run_jobs: ["run_jobs", "Runs the jobs that are waiting."],
        assert_status: ["assert_status ${1:200}", "Checks the status of the last answer."],
        assert_redirect: ["assert_redirect \"/$1\"", "Checks that the last answer sent the browser there."],
        assert_invalid: ["assert_invalid :${1:text}", "Checks that the last form was refused because of this field."]
      }.freeze

      # What can stand behind a word: the names of its options.
      FIELD_OPTIONS = %w[required optional default about].freeze
      OPTIONS = {
        access: %w[role plan], limit: %w[per by], send_mail: %w[to subject from reply_to text], redirect: %w[away notice],
        paginate: %w[per], download: %w[name type], text: %w[status type], describe: %w[name description locale],
        login: %w[path], payments: %w[plans pricing], admin: %w[at], table: %w[show edit search], one: %w[optional],
        string: FIELD_OPTIONS + %w[min max in format], integer: FIELD_OPTIONS + %w[min max in], float: FIELD_OPTIONS + %w[min max in],
        boolean: FIELD_OPTIONS, date: FIELD_OPTIONS, time: FIELD_OPTIONS, object: FIELD_OPTIONS,
        file: %w[required optional max_size types about], list: FIELD_OPTIONS + %w[of min max]
      }.freeze

      TYPES = %w[string integer float boolean date time].freeze

      # Names with a colon, such as `access :user`. The key is the word, or the word and its option.
      SYMBOLS = {
        "access" => %w[public user guest verified recent],
        "kind" => %w[stream raw live socket mcp payment_webhook],
        "login" => %w[password magic_link google github],
        "payments" => %w[stripe polar],
        "limit by" => %w[ip user],
        "list of" => TYPES
      }.freeze
      SHOW_TYPES = TYPES.flat_map { [it, "#{it}?"] }.push("pages").freeze
    end
  end
end
