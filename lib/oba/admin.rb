module Oba
  # The admin panel. Only the tables and columns named in app.rb appear:
  #   admin at: "/admin" do
  #     table Note, show: [:id, :text, :user_id], edit: [:text], search: [:text]
  #   end
  # It is made of plain HTML, so it also works in apps without Svelte.
  class Admin
    Table = Struct.new(:model, :show, :edit, :search, :name) do
      def title = name.tr("_", " ").capitalize
      def singular = model.model_name.human.downcase
      # The column that people recognize a record by, such as the email of a user.
      def label = (search + show).find { it != :id && !parents.key?(it) }
      # { user_id: the belongs_to association }
      def parents = @parents ||= model.reflect_on_all_associations(:belongs_to).reject(&:polymorphic?).to_h { [it.foreign_key.to_sym, it] }
      # The allowed values, if the model has `validates :role, inclusion: { in: [...] }`.
      def choices(column)
        rule = model.validators_on(column).find { it.is_a?(ActiveModel::Validations::InclusionValidator) }
        list = rule && (rule.options[:in] || rule.options[:within])
        list if list.is_a?(Array)
      end
    end
    PER_PAGE = 50
    WEEK = 7 * 24 * 60 * 60

    def initialize(at, &block)
      @at = at
      @block = block
    end

    def call(env)
      request = Request.new(env)
      # A Svelte page can't show this panel inside itself, so the browser is told to load it as a new page.
      return [409, { "x-inertia-location" => request.fullpath }, []] if request.inertia? && request.get?
      # Read again each time in development, because reloading replaces the models.
      @tables = nil if Oba.development?
      parts = request.path_info.split("/").reject(&:empty?)
      status, headers, body = enter(request, parts)
      [status, { "cache-control" => "no-store", "x-robots-tag" => "noindex" }.merge(headers), body]
    end

    # --- used in app.rb ---

    def table(model, show:, edit: [], search: [])
      missing = (show + edit + search) - model.column_names.map(&:to_sym)
      raise SetupError.new("The admin panel names a column that doesn't exist", "#{model}: #{missing.join(", ")}") if missing.any?
      @tables << Table.new(model, show, edit, search, model.table_name.to_s)
    end

    private

    def tables
      @tables || begin
        @tables = []
        instance_eval(&@block)
        @tables
      end
    end

    # --- who may come in ---

    def enter(request, parts)
      return login(request) if parts == ["login"] && !Oba.app!.login_page?
      if request.user.nil?
        request.session["return_to"] = request.fullpath if request.get?
        return go(Oba.app!.login_page? ? Oba.app!.login_path : "#{@at}/login")
      end
      raise HTTPError.new(403) unless admin?(request.user)
      route(request, parts)
    end

    def admin?(user) = user&.role == "admin"

    # Only for apps that have no login page of their own, such as an API.
    def login(request)
      return go(@at) if admin?(request.user)
      return login_form(request) unless request.request_method == "POST"
      email = Auth.normalize(request.input["email"])
      wait = too_many(request, email)
      return login_form(request, email:, error: I18n.t("oba.errors.too_many_attempts", wait: RateLimit.words(wait)), status: 429) if wait
      user = Auth.check(email, request.input["password"])
      # The same answer for every failure, so nobody can find out who is an admin.
      return login_form(request, email:, error: "The email or password is wrong", status: 422) unless admin?(user)
      back = request.session.delete("return_to").to_s
      Auth.login(request, user)
      go(back.start_with?("#{@at}/") ? back : @at)
    end

    def too_many(request, email)
      return if Oba.test? && !RateLimit.on_in_tests
      [RateLimit.hit("admin login ip #{request.client_ip}", 20, 300), RateLimit.hit("admin login email #{email}", 5, 300)].compact.max
    end

    def login_form(request, email: "", error: nil, status: 200)
      html(status, View.render("admin_login", layout: "admin_layout", at: @at, title: "Log in", tables: nil, email:, error:))
    end

    # --- pages ---

    def route(request, parts)
      case [request.request_method, *parts]
      in ["GET"] then home(request)
      in ["POST", "logout"]
        Auth.logout(request)
        go(Oba.app!.login_page? ? "/" : "#{@at}/login")
      in ["GET", name] then list(request, find(name))
      in ["GET", name, "new"] then form(request, find(name), find(name).model.new)
      in ["GET", name, id] then form(request, find(name), record(name, id))
      in ["POST", "jobs", id, "retry"]
        Jobs.retry_failed(Integer(id, exception: false) || raise(HTTPError.new(404)))
        done(request, "", "The job will run again")
      in ["POST", name, "new"] then save(request, find(name), find(name).model.new)
      in ["POST", name, id] then save(request, find(name), record(name, id))
      in ["POST", name, id, "logout"] if find(name).model == ::User then end_logins(request, record(name, id))
      in ["POST", name, id, "delete"] then delete(request, find(name), record(name, id))
      else raise HTTPError.new(404)
      end
    end

    def find(name) = tables.find { it.name == name } || raise(HTTPError.new(404))

    def record(name, id)
      find(name).model.find(Integer(id, exception: false) || raise(HTTPError.new(404)))
    end

    def home(request)
      backup = begin
        Backup.list.first
      rescue StandardError
        nil
      end
      counts = tables.map do |table|
        recent = table.model.where(created_at: (Time.now - WEEK)..).count if table.model.column_names.include?("created_at")
        [table, table.model.count, recent]
      end
      page(request, "admin_home", title: "Overview", counts:, failed: Jobs.failed.limit(20).to_a, waiting: Jobs.waiting.count, backup:)
    end

    def list(request, table)
      input = request.query_input
      text = input["q"].to_s.strip
      rows = table.model.all
      if !text.empty? && table.search.any?
        like = "%#{table.model.sanitize_sql_like(text)}%"
        rows = table.search.map { |column| rows.where(table.model.arel_table[column].matches(like, "\\")) }.reduce(:or)
      end
      # /admin/notes?user_id=5 shows the notes of one user.
      column = (table.parents.keys & table.show).find { input.key?(it.to_s) }
      if column
        owner = table.parents[column].klass.find_by(id: Integer(input[column.to_s].to_s, exception: false)) or raise HTTPError.new(404)
        rows = rows.where(column => owner.id)
      end
      sort = table.show.find { it.to_s == input["sort"].to_s.delete_prefix("-") }
      rows = sort && !input["sort"].start_with?("-") ? rows.order(sort) : rows.order((sort || table.model.primary_key) => :desc)
      rows = rows.includes(table.parents.values_at(*(table.parents.keys & table.show)).map(&:name))
      pages = Pagination.new(rows, page: input["page"].to_s.to_i, per: PER_PAGE)
      filter = column ? { column => owner.id } : {}
      page(request, "admin_list", title: table.title, table:, pages:, rows: pages.items, text:, sort: input["sort"].to_s, filter:, owner:, owner_table: owner && table_of(owner.class))
    end

    def form(request, table, record, errors: {}, status: 200)
      raise HTTPError.new(404) if record.new_record? && table.edit.empty?
      title = record.new_record? ? "New #{table.singular}" : name_of(record, table)
      page(request, "admin_form", status:, title:, table:, record:, errors:, children: record.new_record? ? [] : children(record), myself: record == request.user)
    end

    # The tables whose records belong to this one, such as the notes of a user.
    def children(record)
      tables.flat_map do |table|
        table.parents.select { |column, parent| parent.klass == record.class && table.show.include?(column) }.keys
          .map { |column| [table, column, table.model.where(column => record.id).count] }
      end
    end

    # --- changes ---

    def save(request, table, record)
      input = request.input
      # Only the columns named in app.rb can change, whatever the form contains.
      table.edit.each do |column|
        type = table.model.columns_hash[column.to_s]
        value = type.type == :boolean ? input[column.to_s] == "1" : input[column.to_s].to_s
        value = nil if value == "" && type.null
        record[column] = value
      end
      if record == request.user && !admin?(record)
        return form(request, table, record, errors: { role: "You can't remove your own admin role" }, status: 422)
      end
      record.save!
      Oba.log.info("admin change", by: request.user.id, table: table.name, id: record.id)
      done(request, table.name, "Saved")
    rescue ActiveRecord::RecordInvalid
      errors = record.errors.to_hash(true).transform_values(&:first)
      # A message about a column that isn't in the form is shown above it.
      general = errors.except(*table.edit).values
      form(request, table, record, errors: errors.slice(*table.edit).merge(general.any? ? { form: general.join(". ") } : {}), status: 422)
    rescue ActiveRecord::RecordNotUnique
      form(request, table, record, errors: { form: "Another #{table.singular} already has one of these values" }, status: 422)
    rescue ActiveRecord::NotNullViolation
      form(request, table, record, errors: { form: "A value that can't be empty is missing" }, status: 422)
    rescue ActiveRecord::RecordNotSaved, ActiveRecord::StatementInvalid => e
      form(request, table, record, errors: { form: e.message.lines.first.chomp }, status: 422)
    end

    def delete(request, table, record)
      return problem(request, "You can't delete your own account here", "Ask another admin.") if record == request.user
      record.destroy!
      Oba.log.info("admin delete", by: request.user.id, table: table.name, id: record.id)
      done(request, table.name, "Deleted")
    rescue ActiveRecord::InvalidForeignKey, ActiveRecord::RecordNotDestroyed
      problem(request, "This can't be deleted", "Other records still use it.")
    end

    def end_logins(request, user)
      Auth.end_sessions(user, except: request.login_session)
      Auth.end_api_tokens(user)
      Oba.log.info("admin ended logins", by: request.user.id, id: user.id)
      done(request, "#{user.class.table_name}/#{user.id}", "Logged out everywhere")
    end

    def problem(request, title, text) = page(request, "admin_message", status: 422, title:, text:)

    def done(request, path, message)
      request.session["admin_message"] = message
      go("#{@at}/#{path}".chomp("/"))
    end

    # --- HTML ---

    def go(path) = [303, { "location" => path }, []]
    def html(status, text) = [status, { "content-type" => "text/html; charset=utf-8" }, [text]]

    def page(request, name, status: 200, **locals)
      html(status, View.render(name, layout: "admin_layout", at: @at, tables:, me: request.user, here: request.path_info.split("/")[1],
        website: Oba.app!.website?, message: request.session.delete("admin_message"), value: method(:value), words: method(:words), **locals))
    end

    def table_of(model) = tables.find { it.model == model }

    # "ada@example.com" or "Note 5"
    def name_of(record, table = table_of(record.class))
      # The saved value, so the title stays the same while a form shows a mistake.
      text = table&.label && record.attribute_in_database(table.label).to_s.strip
      text.to_s.empty? ? "#{record.class.model_name.human} #{record.id}" : short(text)
    end

    # user_id -> "User", verified_at -> "Verified at"
    def words(column) = column.to_s.delete_suffix("_id").tr("_", " ").capitalize

    # One value as HTML. An id of another record becomes a link to it.
    def value(table, record, column)
      parent = table.parents[column] && record.public_send(table.parents[column].name)
      return escape(plain(record[column])) unless parent
      target = table_of(parent.class)
      target ? %(<a href="#{@at}/#{target.name}/#{parent.id}">#{escape(name_of(parent, target))}</a>) : escape(name_of(parent, nil))
    end

    def plain(value)
      case value
      when Time, DateTime then value.strftime("%Y-%m-%d %H:%M")
      when true then "Yes"
      when false then "No"
      else short(value.to_s)
      end
    end

    def short(text) = text.length > 80 ? "#{text[0, 80]}…" : text
    def escape(text) = Rack::Utils.escape_html(text)
  end
end
