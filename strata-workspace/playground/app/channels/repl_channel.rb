# The client connects with identifier {"channel":"ReplChannel","token":...} and sends
# { action: 'eval', code }. ActionCable constantizes the identifier string, so this class has to
# be named ReplChannel, and the handler has to be named eval.
class ReplChannel < ApplicationCable::Channel
  RATE_LIMIT = ENV.fetch('PG_RATE_LIMIT_PER_MINUTE', 20).to_i

  def subscribed
    @key = session_key

    result = ReplSession.fetch(@key)
    @session = result[:session]

    transmit(type: 'welcome', ruby_version: RUBY_VERSION, reused: result[:reused])
    transmit(type: 'status', status: 'idle')
  rescue ReplSession::Error => e
    transmit(type: 'status', status: 'error', message: e.message)
  end

  # Deliberately named `eval`: the client sends action "eval".
  def eval(data)
    code = data['code'].to_s
    if code.strip.empty?
      transmit(type: 'result', ok: false, output: '', error: 'nothing to evaluate', result: nil, need_more: false)
      return
    end

    unless RateLimiter.allow?("repl:#{@key}", RATE_LIMIT)
      transmit(type: 'result', ok: false, output: '', error: "rate limit: #{RATE_LIMIT} evals per minute", result: nil, need_more: false)
      return
    end

    @session ||= ReplSession.fetch(@key)[:session]
    transmit(type: 'status', status: 'evaluating')

    response = @session.run(code)
    transmit(response)

    # A blank-line flush is not a result, so the client keeps its buffered block.
    if response['need_more']
      transmit(type: 'status', status: 'idle')
      return
    end

    if response['reset']
      ReplSession.forget(@key)
      @session = nil
      transmit(type: 'status', status: 'idle', message: 'REPL session reset')
      return
    end

    transmit(type: 'status', status: 'idle')
  rescue ReplSession::Error => e
    transmit(type: 'status', status: 'error', message: e.message)
  end

  # Keep the worker alive: the client reconnects often and expects its variables to still be
  # there. Reap_idle! handles sessions that go quiet for PG_REPL_IDLE_TIMEOUT seconds.
  def unsubscribed
    stop_all_streams
  end

  private

  # A WebSocket handshake cannot read the cookie session, so the token in the identifier is the
  # identity here; it also keys the session registry.
  def session_key
    current_user&.id || "anon:#{params['token'].to_s[0, 64]}"
  end
end
