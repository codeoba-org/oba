require "zlib"
require "open3"

module Oba
  # Copies the database, checks the copy and saves it to BACKUP_URL.
  module Backup
    # schedule "every day at 03:00 UTC", Oba::Backup::Daily
    class Daily < Job
      retries 2

      def call
        Backup.make
      rescue => e
        tell_admins(e.message) if Oba.app!.user_model?
        raise
      end

      private

      def tell_admins(problem)
        ::User.where(role: "admin").pluck(:email).each do |to|
          send_mail to:, subject: "The backup of #{site.name} failed",
            text: "The database backup did not work:\n\n#{problem}\n\noba tries again soon. Run `oba backup` to test it yourself."
        end
      end
    end

    class << self
      def place = Storage.open(Oba.settings.backup_url || "file://data/backups")
      def list = place.list("backups/").select { it.match?(/\.(db|dump)\.gz\z/) }.reverse

      # Returns the key of the new copy.
      def make
        Dir.mktmpdir("oba-backup") do |folder|
          sqlite = Database.sqlite?
          copy = File.join(folder, "copy")
          sqlite ? copy_sqlite(copy) : copy_postgres(copy)
          packed = "#{copy}.gz"
          Zlib::GzipWriter.open(packed) { |gz| File.open(copy, "rb") { IO.copy_stream(it, gz) } }
          key = "backups/#{Time.now.utc.strftime("%Y-%m-%d-%H%M%S")}.#{sqlite ? "db" : "dump"}.gz"
          store = place
          File.open(packed, "rb") { store.put(key, it, type: "application/gzip") }
          clean(store)
          key
        end
      end

      # Writes a copy into a new file or a new Postgres database. Never changes the current one.
      def restore(key, target)
        Dir.mktmpdir("oba-restore") do |folder|
          packed = File.join(folder, "copy.gz")
          copy = File.join(folder, "copy")
          key = "backups/#{key}" unless key.start_with?("backups/")
          raise SetupError.new("There is no backup called #{key}", hint: "See: oba backup list") unless place.exists?(key)
          place.download(key, packed)
          Zlib::GzipReader.open(packed) { |gz| File.open(copy, "wb") { |f| IO.copy_stream(gz, f) } }
          key.end_with?(".db.gz") ? restore_sqlite(copy, target) : restore_postgres(copy, target)
        end
      end

      # Keeps the newest copy of each of the last 7 days and of each of the last 4 weeks.
      def clean(store = place)
        keys = store.list("backups/").select { it.match?(%r{\Abackups/\d{4}-\d\d-\d\d-\d{6}\.}) }.sort.reverse
        day = ->(key) { Date.strptime(key[%r{backups/(\d{4}-\d\d-\d\d)}, 1], "%Y-%m-%d") }
        days = keys.group_by(&day).first(7).map { |_, list| list.first }
        weeks = keys.group_by { |key| day.(key).strftime("%G-%V") }.first(4).map { |_, list| list.first }
        (keys - days - weeks).each { store.delete(it) }
      end

      private

      def copy_sqlite(copy)
        Database.execute("VACUUM INTO #{ActiveRecord::Base.with_connection { it.quote(copy) }}") # safe while the app is running
        check_sqlite(copy)
      end

      def check_sqlite(file)
        db = SQLite3::Database.new(file, readonly: true)
        result = db.get_first_value("PRAGMA integrity_check")
        raise "The copy is damaged: #{result}" unless result == "ok"
      ensure
        db&.close
      end

      def restore_sqlite(copy, target)
        file = File.expand_path(target, Oba.root)
        raise SetupError.new("#{target} already exists", hint: "Give the name of a new file.") if File.exist?(file)
        check_sqlite(copy)
        FileUtils.mkdir_p(File.dirname(file))
        FileUtils.cp(copy, file)
      end

      def copy_postgres(copy)
        run("pg_dump", "--format=custom", "--file=#{copy}")
        run("pg_restore", "--list", copy)
      end

      def restore_postgres(copy, target)
        raise SetupError.new("#{target.inspect} is not a database name", hint: "Use letters, numbers and _.") unless target.match?(/\A[a-z][a-z0-9_]*\z/)
        run("createdb", target)
        run("pg_restore", "--no-owner", "--exit-on-error", "--dbname=#{target}", copy)
      end

      # The password goes through the environment, because other users can see command arguments.
      def run(*command)
        url = URI(Oba.settings.database_url)
        env = { "PGHOST" => url.host, "PGPORT" => url.port&.to_s, "PGUSER" => url.user && URI.decode_www_form_component(url.user),
          "PGPASSWORD" => url.password && URI.decode_www_form_component(url.password), "PGDATABASE" => url.path.delete_prefix("/") }.compact
        out, status = Open3.capture2e(env, *command)
        raise "#{command.first} did not work: #{out.lines.last(5).join}" unless status.success?
      rescue Errno::ENOENT
        raise SetupError.new("#{command.first} is not installed", hint: "Install the Postgres client programs, in the same version as the server or newer.")
      end
    end
  end
end
