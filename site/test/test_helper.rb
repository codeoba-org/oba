ENV["OBA_ENV"] = "test"
ENV["DATABASE_URL"] = ENV.fetch("TEST_DATABASE_URL", "sqlite::memory:")
require_relative "../app"
require "oba/test"
require "minitest/autorun"

Oba::Database.migrate
