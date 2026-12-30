require "fugit"

module Oba
  # Background work, stored in the app's database.
  #   SendWelcome.later(user.id)
  #   SendWelcome.in(600, user.id)
  class Job
    class << self
      # How often a failed job is tried again: `retries 3`
      def retries(count = nil) = count ? @retries = count : @retries || 10

      def later(*args) = at(Time.now, *args)
      def in(seconds, *args) = at(Time.now + seconds, *args)

      def at(time, *args)
        text = ::JSON.generate(args)
        unless ::JSON.parse(text) == args
          raise ArgumentError, "#{name} got arguments that can't be stored. Use strings, numbers, true, false, nil, arrays and hashes with string keys. For a record, pass its id."
        end
        Database::QueuedJob.create!(job: name, args: text, run_at: time).id
      end
    end

    include Helpers
  end

  # Finds waiting jobs and runs them. `oba start` runs one worker process.
  class Jobs
    STALE = 120      # a job whose worker hasn't been heard from for this long is tried again
    HEARTBEAT = 20

    class << self
      def parse_schedule(text)
        cron = Fugit.parse_cronish(text)
        cron || raise(SetupError.new("The schedule #{text.inspect} can't be read", hint: 'Write it like "every day at 03:00 Europe/Istanbul" or "every 15 minutes".'))
      end

      def waiting = Database::QueuedJob.where(failed_at: nil).order(:run_at)
      def failed = Database::QueuedJob.where.not(failed_at: nil).order(failed_at: :desc)
      def retry_failed(id) = failed.where(id:).update_all(failed_at: nil, attempts: 0, run_at: Time.now, locked_at: nil)

      # Runs everything that is due, in this thread. Used by tests.
      def run_all(limit: 1000)
        worker = new(threads: 0)
        count = 0
        count += 1 while count < limit && worker.run_one
        count
      end
    end

    def initialize(threads: ENV.fetch("OBA_JOB_THREADS", 5).to_i)
      @threads = threads
      @name = "#{Socket.gethostname}:#{Process.pid}:#{SecureRandom.hex(4)}"
      @running = {}
      @lock = Mutex.new
      @stopping = false
    end

    def start
      workers = Array.new(@threads) { Thread.new { work } }
      helper = Thread.new { look_after }
      sleep 0.2 until @stopping
      deadline = Time.now + ENV.fetch("OBA_STOP_TIMEOUT", 25).to_i
      workers.each { |t| t.join([deadline - Time.now, 0].max) }
      helper.kill
      # Jobs that didn't finish in time become free for the next worker.
      Database::QueuedJob.where(locked_by: @name).update_all("locked_at = NULL, locked_by = NULL, attempts = attempts - 1")
    end

    def stop = @stopping = true

    # Takes one job and runs it. Returns nil if there is none.
    def run_one
      job = take or return nil
      @lock.synchronize { @running[job[:id]] = true }
      from = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      begin
        Object.const_get(job[:job]).new.call(*::JSON.parse(job[:args]))
        job.delete
        ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - from) * 1000).round
        Oba.log.info("job done", job: job[:job], ms:)
      rescue StandardError, NotImplementedError, LoadError, SyntaxError => e
        fail_job(job, e)
      ensure
        @lock.synchronize { @running.delete(job[:id]) }
      end
      true
    end

    def run_schedules(now = Time.now)
      Oba.app!.schedules.each do |schedule|
        table = Database::Schedule
        row = table.find_by(name: schedule[:name])
        following = schedule[:cron].next_time(now).to_t
        if row.nil?
          table.insert({ name: schedule[:name], time: schedule[:time], next_run_at: following })
        elsif row[:time] != schedule[:time]
          row.update!(time: schedule[:time], next_run_at: following)
        elsif row[:next_run_at] <= now
          ActiveRecord::Base.transaction do
            # Only one server can move the time forward, so the job is added once.
            moved = table.where(name: schedule[:name], next_run_at: row[:next_run_at]).update_all(next_run_at: following)
            Object.const_get(schedule[:job]).later(*schedule[:args]) if moved == 1
          end
        end
      end
    end

    private

    def work
      until @stopping
        begin
          sleep(0.5) unless run_one
        rescue ActiveRecord::ActiveRecordError => e
          Oba.log.error("jobs can't reach the database", error: e.message)
          sleep 2
        end
      end
    end

    def take
      now = Time.now
      jobs = Database::QueuedJob.where(failed_at: nil, run_at: ..now)
      free = jobs.where(locked_at: nil).or(jobs.where(locked_at: ...now - STALE)).order(:run_at, :id)
      ActiveRecord::Base.transaction do
        job = free.lock("FOR UPDATE SKIP LOCKED").first or next nil # SQLite has one writer at a time and ignores the lock
        # Counted before it runs, so a job that kills the process can't do so forever.
        if job[:attempts] > 50
          job.update!(failed_at: now, error: "Stopped after 50 attempts that never finished")
          next nil
        end
        job.update!(locked_at: now, locked_by: @name, attempts: job[:attempts] + 1)
        job
      end
    end

    def fail_job(job, error)
      Oba.log.exception(error, job: job[:job], attempt: job[:attempts])
      allowed = Object.const_defined?(job[:job]) ? Object.const_get(job[:job]).retries : 0
      text = "#{error.class}: #{error.message}\n#{Array(error.backtrace).first(10).join("\n")}"
      done = job[:attempts] > allowed
      wait = job[:attempts]**4 + 10 + rand(10)
      job.update!(error: text, locked_at: nil, locked_by: nil,
        failed_at: done ? Time.now : nil, run_at: Time.now + (done ? 0 : wait))
      Oba.log.error("job gave up", job: job[:job], id: job[:id]) if done
    end

    # Keeps running jobs locked, starts schedules and removes old rows.
    def look_after
      last_beat = last_clean = Time.at(0)
      until @stopping
        begin
          run_schedules
          if Time.now - last_beat > HEARTBEAT
            ids = @lock.synchronize { @running.keys }
            Database::QueuedJob.where(id: ids, locked_by: @name).update_all(locked_at: Time.now) if ids.any?
            last_beat = Time.now
          end
          if Time.now - last_clean > 3600
            [Auth, RateLimit, Cache].each(&:clean)
            last_clean = Time.now
          end
        rescue ActiveRecord::ActiveRecordError => e
          Oba.log.error("jobs can't reach the database", error: e.message)
        end
        sleep 1
      end
    end
  end
end
