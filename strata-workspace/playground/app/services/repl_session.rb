# One long-lived REPL worker process per user, kept in an in-process registry so state survives
# reconnects. Pairs with the async ActionCable adapter in config/cable.yml; if you move to
# multiple Puma workers, this registry has to move to Redis.
class ReplSession
  RUBY_BIN = ENV.fetch('RUBY_BIN', 'ruby').freeze
  WORKER_PATH = File.expand_path('../../lib/repl_worker.rb', __dir__)
  MAX_SESSIONS = ENV.fetch('PG_MAX_REPL_SESSIONS', 20).to_i
  IDLE_TIMEOUT = ENV.fetch('PG_REPL_IDLE_TIMEOUT', 900).to_i
  EVAL_TIMEOUT = ENV.fetch('PG_REPL_EVAL_TIMEOUT', 10).to_i

  MUTEX = Mutex.new
  REGISTRY = {}

  class Error < StandardError; end
  class FullError < Error; end
  class DeadError < Error; end
  class TimeoutError < Error; end

  attr_reader :key, :last_used

  def self.fetch(key)
    MUTEX.synchronize do
      existing = REGISTRY[key]
      if existing&.alive?
        existing.touch
        return { session: existing, reused: true }
      end

      REGISTRY.delete(key)
      reap_idle!
      raise FullError, "REPL is full (#{MAX_SESSIONS} concurrent sessions)" if REGISTRY.size >= MAX_SESSIONS

      session = new(key)
      REGISTRY[key] = session
      { session: session, reused: false }
    end
  end

  def self.forget(key)
    MUTEX.synchronize do
      session = REGISTRY.delete(key)
      session&.close
    end
  end

  def self.reap_idle!
    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    REGISTRY.to_a.each do |key, session|
      next if session.alive? && (now - session.last_used) < IDLE_TIMEOUT
      REGISTRY.delete(key)
      session.close
    end
  end

  def self.count
    MUTEX.synchronize { REGISTRY.size }
  end

  def initialize(key)
    @key = key
    @last_used = monotonic
    @dead = false
    @responses = Queue.new

    command_in, command_out = IO.pipe
    protocol_in, protocol_out = IO.pipe

    begin
      @pid = Process.spawn([RUBY_BIN, WORKER_PATH], in: command_in, out: protocol_out, pgroup: true)
    rescue StandardError => e
      [command_in, command_out, protocol_in, protocol_out].each { |io| io.close rescue nil }
      raise Error, "could not start the REPL worker: #{e.message}"
    end

    command_in.close
    protocol_out.close

    @command_in = command_out
    @protocol_out = protocol_in

    @monitor = Thread.new do
      begin
        while (line = @protocol_out.gets)
          @responses << line
        end
      rescue IOError, Errno::EBADF
        nil
      end
      @dead = true
    end
  end

  def run(code)
    raise DeadError, 'REPL worker is not running' if dead?

    @command_in.puts(JSON.dump({ 'code' => code }))
    touch

    line = poll(EVAL_TIMEOUT + 2)
    raise TimeoutError, "no reply from the REPL within #{EVAL_TIMEOUT + 2}s" if line.nil?

    JSON.parse(line)
  end

  def alive?
    !dead?
  end

  def dead?
    @dead || @monitor.nil? || !@monitor.alive?
  end

  def touch
    @last_used = monotonic
  end

  def close
    @dead = true
    [@command_in, @protocol_out].each { |io| io.close rescue nil }
    return unless @pid

    begin
      Process.detach(@pid)
      Process.kill('TERM', -@pid)
    rescue StandardError
      Process.kill('TERM', @pid) rescue nil
    end
    @pid = nil
  end

  private

  def poll(timeout)
    deadline = monotonic + timeout
    loop do
      begin
        return @responses.pop(true)
      rescue ThreadError
        nil
      end

      remaining = deadline - monotonic
      break if remaining <= 0
      sleep [remaining, 0.05].min
    end
    nil
  end

  def monotonic
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
