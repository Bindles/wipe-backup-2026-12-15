# Fixed-window limiter for the run endpoint. In-process, so it only guards one Puma worker;
# behind several workers move this to Redis.
class RateLimiter
  WINDOW_SECONDS = 60
  MAX_KEYS = 5_000

  MUTEX = Mutex.new
  EVENTS = Hash.new { |hash, key| hash[key] = [] }

  def self.allow?(key, limit)
    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    MUTEX.synchronize do
      hits = EVENTS[key].select { |t| now - t < WINDOW_SECONDS }
      return false if hits.size >= limit

      hits << now
      EVENTS[key] = hits
      prune(now)
      true
    end
  end

  def self.prune(now)
    return if EVENTS.size <= MAX_KEYS
    EVENTS.reject! { |_key, hits| hits.empty? || now - hits.last >= WINDOW_SECONDS }
  end
end
