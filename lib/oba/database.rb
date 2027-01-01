require "active_record"

module Oba
  # Connects Active Record, runs migrations and holds oba's own tables.
  module Database
    MIGRATION = ActiveRecord::Migration[8.1]

    # A row of one of oba's own tables, such as Database::Session.
    class Table < ActiveRecord::Base
      self.abstract_class = true
    end

    { Session: "sessions", Identity: "identities", AuthToken: "auth_tokens", APIToken: "api_tokens",
      QueuedJob: "oba_jobs", Schedule: "oba_schedules", Limit: "oba_limits", CachedValue: "oba_cache", LiveMessage: "oba_live",
      PaymentCustomer: "payment_customers", Subscription: "subscriptions", PaymentEvent: "payment_events",
      OAuthGrant: "oauth_grants", OAuthToken: "oauth_tokens" }.each do |name, table|
      const_set(name, Class.new(Table) { self.table_name = table })
    end

    # Migrations that have run.
    class Applied < Table
      self.table_name = "schema_migrations"
      self.primary_key = "filename"
    end

    class << self
      def connect(url, root:)
        ActiveRecord::Base.belongs_to_required_by_default = true
        ActiveRecord::Base.establish_connection(url.start_with?("sqlite:") ? sqlite(url, root) : { url:, pool: })
        log_queries
        ActiveRecord::Base.with_connection(&:verify!)
        true
      rescue ActiveRecord::ActiveRecordError => e
        raise SetupError.new("The database can't be reached", e.message, hint: "Check DATABASE_URL.")
      rescue LoadError => e
        raise SetupError.new("A gem for the database is missing", e.message, hint: "Run: bundle add #{url.start_with?("sqlite:") ? "sqlite3" : "pg"}")
      end

      def disconnect = ActiveRecord::Base.connection_handler.clear_all_connections!(:all)
      def sqlite? = ActiveRecord::Base.with_connection { it.adapter_name == "SQLite" }
      def pool = ENV.fetch("OBA_THREADS", 5).to_i + 5
      def execute(sql) = ActiveRecord::Base.with_connection { it.execute(sql) }

      # Forgets the columns of every table, because a migration may have changed them.
      def forget_columns
        ActiveRecord::Base.schema_cache.clear!
        Table.subclasses.each(&:reset_column_information)
      end

      # Rows as hashes: Oba.sql("SELECT * FROM notes WHERE id = ?", 5)
      def sql(text, *values)
        ActiveRecord::Base.with_connection do |db|
          db.select_all(ActiveRecord::Base.sanitize_sql_array([text, *values])).map { it.transform_keys(&:to_sym) }
        end
      end

      # --- migrations ---

      def folder = Oba.app!.path("migrations")
      def files = Dir[File.join(folder, "*.rb")].map { File.basename(it) }.sort

      def applied
        return [] unless ActiveRecord::Base.with_connection { it.table_exists?("schema_migrations") }
        Applied.order(:filename).pluck(:filename)
      end

      def pending = files - applied

      # With a block, the block gets each file and its work, so it can show the progress.
      def migrate
        Oba.app!.connect
        ActiveRecord::Base.with_connection { |db| db.create_table(:schema_migrations, id: false, if_not_exists: true) { it.string :filename, primary_key: true } }
        pending.each do |file|
          work = -> { run(file, :up) { Applied.create!(filename: file) unless Applied.exists?(file) } }
          block_given? ? yield(file, work) : work.call
        end
      end

      # Undoes the last migration and returns its name.
      def undo
        file = applied.last or raise SetupError.new("There is no migration to undo")
        raise SetupError.new("The file of the last migration is gone", "migrations/#{file}") unless files.include?(file)
        run(file, :down) { Applied.delete(file) == 1 }
        file
      end

      private

      # Changes the database and notes it down together, so a migration that fails leaves nothing behind.
      # `yield` returns false if another server was faster.
      def run(file, direction)
        ActiveRecord::Migration.verbose = false
        without_foreign_keys do
          ActiveRecord::Base.transaction do
            execute("LOCK TABLE schema_migrations IN EXCLUSIVE MODE") unless sqlite?
            migration(file).new(file, nil).migrate(direction) if yield
          end
        end
        forget_columns
        tell_running_app
      rescue ActiveRecord::IrreversibleMigration
        raise SetupError.new("This migration can't be undone", "migrations/#{file}", hint: "Write a new migration that changes it back.")
      rescue ActiveRecord::ActiveRecordError, ArgumentError, NameError => e
        line = e.backtrace.to_a.find { it.start_with?(folder) }&.slice(/:(\d+)/, 1)
        raise SetupError.new("A migration did not work", "migrations/#{file}#{":#{line}" if line}\n#{e.message.lines.first&.chomp}", hint: "Nothing in it was saved. Fix the file, then run: oba migrate")
      ensure
        ActiveRecord::Base.release_connection # a migration keeps its connection, which other threads need
      end

      # `oba dev` watches this file, and reads the columns again.
      def tell_running_app
        return unless Oba.development?
        FileUtils.mkdir_p(Oba.app!.path("tmp"))
        FileUtils.touch(Oba.app!.path("tmp/migrated"))
      end

      # The file is the body of an ordinary Active Record migration.
      def migration(file)
        path = File.join(folder, file)
        Class.new(MIGRATION) { define_method(:change) { instance_eval(File.read(path), path) } }
      end

      # SQLite changes some columns by building the table again. Foreign keys would then delete the rows that point to it.
      def without_foreign_keys
        return yield unless sqlite?
        ActiveRecord::Base.with_connection do |db|
          db.execute("PRAGMA foreign_keys = OFF")
          yield
        ensure
          db.execute("PRAGMA foreign_keys = ON")
        end
      end

      def sqlite(url, root)
        name = url.delete_prefix("sqlite:").delete_prefix("//")
        memory = name.empty? || name == ":memory:"
        file = memory ? ":memory:" : File.expand_path(name, root)
        FileUtils.mkdir_p(File.dirname(file)) unless memory
        { adapter: "sqlite3", database: file, timeout: 5000, pool: memory ? 1 : pool }
      end

      # Sends each query to the current request's trace, for the debug page.
      def log_queries
        @log ||= ActiveSupport::Notifications.subscribe("sql.active_record") do |event|
          trace = Trace.current or next
          next if %w[SCHEMA TRANSACTION].include?(event.payload[:name])
          values = event.payload[:type_casted_binds]
          trace.query(event.payload[:sql], values.respond_to?(:call) ? values.call : values, event.duration.round(2))
        end
      end
    end
  end
end
