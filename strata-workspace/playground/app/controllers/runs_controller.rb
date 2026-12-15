class RunsController < ApplicationController
  RATE_LIMIT = ENV.fetch('PG_RATE_LIMIT_PER_MINUTE', 20).to_i
  MAX_CODE_BYTES = 50_000

  def create
    key = current_user&.id || request.ip
    unless RateLimiter.allow?(key, RATE_LIMIT)
      render json: { error: "rate limit: #{RATE_LIMIT} runs per minute" }, status: 429
      return
    end

    code = params[:code].to_s
    if code.bytesize > MAX_CODE_BYTES
      render json: { error: "code is too long (max #{MAX_CODE_BYTES} bytes)" }, status: 422
      return
    end

    run = Run.new(
      user: current_user,
      language: params[:language],
      code: code,
      flags: params[:flags].to_s[0, 200],
      mode: params[:mode].to_s
    )

    if run.invalid?
      render json: { error: run.errors.full_messages.first }, status: 422
      return
    end

    run.execute!
    render json: run.payload
  end

  def index
    scope = current_user ? current_user.runs : Run.where(user_id: nil)
    render json: scope.order(created_at: :desc).limit(25).map do |r|
      {
        id: r.id, language: r.language, code: r.code.to_s[0, 200],
        stdout: r.stdout.to_s[0, 200], exit: r.exit_code, ms: r.duration_ms,
        created_at: r.created_at
      }
    end
  end
end
