ENV["OBA_ENV"] = "test"
ENV["DATABASE_URL"] ||= "sqlite::memory:"
ENV["STORAGE_URL"] = "file:///tmp/oba-test-files-#{Process.pid}"
ENV["BACKUP_URL"] = "#{ENV["STORAGE_URL"]}/backups"
$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "oba"
require "oba/test"
require "minitest/autorun"
require "puma"
require "puma/server"

require_relative "app/app"
Oba.app!.connect
unless Oba::Database.sqlite?
  # The whole database is emptied, so only a database made for tests may be used.
  name = Oba.sql("SELECT current_database() AS name").first[:name]
  abort "The database #{name} must end in _test" unless name.end_with?("_test")
  Oba::Database.execute("DROP SCHEMA public CASCADE; CREATE SCHEMA public")
end
Oba::Database.migrate
Minitest.after_run { FileUtils.rm_rf(ENV["STORAGE_URL"].delete_prefix("file://")) }

# Runs a Rack app on a free port of this computer.
def serve(app, threads: 5)
  server = Puma::Server.new(app, nil, { min_threads: threads, max_threads: threads, log_writer: Puma::LogWriter.null, force_shutdown_after: 0 })
  port = server.add_tcp_listener("127.0.0.1", 0).addr[1]
  server.run
  Minitest.after_run { server.stop(true) }
  port
end
