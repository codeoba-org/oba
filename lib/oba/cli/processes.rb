require "socket"

module Oba
  module CLI
    # Starts several programs, restarts any that crash and stops them together.
    class Processes
      Program = Struct.new(:name, :env, :command, :pid, :started_at, :fails, :restart_at)

      def initialize = @programs = []

      def add(name, env, *command) = @programs << Program.new(name, env, command, nil, nil, 0, nil)

      def run
        %w[TERM INT].each { |signal| trap(signal) { @stopping = true } }
        @programs.each { start(it) }
        until @stopping
          @programs.each { check(it) }
          sleep 0.2
        end
        stop
      end

      def self.free_port(wanted = 0)
        server = TCPServer.new("127.0.0.1", wanted)
        server.addr[1]
      rescue Errno::EADDRINUSE, Errno::EACCES
        free_port(wanted + 1)
      ensure
        server&.close
      end

      private

      def start(program)
        program.pid = Process.spawn(program.env, *program.command, pgroup: true)
        program.started_at = Time.now
        program.restart_at = nil
      end

      def check(program)
        if program.pid.nil?
          start(program) if Time.now >= program.restart_at
          return
        end
        return unless Process.waitpid(program.pid, Process::WNOHANG)
        program.pid = nil
        program.fails = Time.now - program.started_at > 60 ? 1 : program.fails + 1
        wait = [2**(program.fails - 1), 30].min
        program.restart_at = Time.now + wait
        Oba.log.error("#{program.name} stopped", status: $?.exitstatus || $?.termsig, restart_in: "#{wait}s")
      end

      # Asks every program to finish, and ends the ones that don't within 30 seconds.
      def stop
        running = @programs.select(&:pid)
        running.each { signal("TERM", it) }
        deadline = Time.now + 30
        while running.any? && Time.now < deadline
          running.reject! { Process.waitpid(it.pid, Process::WNOHANG) }
          sleep 0.1
        end
        running.each { signal("KILL", it) }
      end

      def signal(name, program)
        Process.kill(name, -program.pid)
      rescue Errno::ESRCH
        nil
      end
    end
  end
end
