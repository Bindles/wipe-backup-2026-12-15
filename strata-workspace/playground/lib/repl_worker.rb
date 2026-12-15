#!/usr/bin/env ruby
# Stateful Ruby worker behind the ActionCable REPL channel.
#
# Protocol (one JSON object per line, in both directions):
#   parent -> worker: {"code": "..."}
#   worker -> parent: {"type":"result","output":"...","result":"...","error":null,
#                      "ok":true,"need_more":false,"ms":12,"truncated":false,"reset":false}
#
# Everything the user's code prints is captured into buffers and reported inside the response,
# so the protocol pipe stays clean. Use $stdout inside evaluated code; writing to the STDOUT
# constant would corrupt the framing.

require 'json'
require 'ripper'
require 'stringio'
require 'timeout'

EVAL_TIMEOUT = ENV.fetch('PG_REPL_EVAL_TIMEOUT', 10).to_i
MAX_OUTPUT = ENV.fetch('PG_MAX_OUTPUT_BYTES', 20_000).to_i
MAX_RESULT = 2_000

PROTOCOL = $stdout
PROTOCOL.sync = true

CAPTURED_OUT = StringIO.new
CAPTURED_ERR = StringIO.new
$stdout = CAPTURED_OUT
$stderr = CAPTURED_ERR

BINDING = binding

# A trailing block opener, operator or unterminated literal means IRB would keep reading the
# block, so we report need_more instead of an error. A genuine syntax error does not.
CONTINUATION = /(\{\s*\z|do\s*(\|[^|]*\|)?\s*\z|=>\s*\z|,\s*\z|\\\z|(?:&&|\|\||\.)\z|\|\w*\|\s*\z|then\s*\z)$/
UNFINISHED_ERROR = /end-of-input|unexpected \$end|unterminated|heredoc/

def drain(io)
  text = io.string.to_s
  io.truncate(0)
  io.rewind
  text.byteslice(0, MAX_OUTPUT)
end

def elapsed_ms(started)
  ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
end

def unfinished?(source)
  return false if source.strip.empty?

  if defined?(RubyVM::AbstractSyntaxTree)
    begin
      RubyVM::AbstractSyntaxTree.parse(source)
      return false
    rescue StandardError => e
      return true if e.message.to_s.match?(UNFINISHED_ERROR)
    end
  end

  source.lines.last.to_s.strip.match?(CONTINUATION) ? true : false
end

def respond(payload)
  PROTOCOL.puts(JSON.dump(payload))
end

loop do
  line = STDIN.gets
  break if line.nil?

  command = begin
    JSON.parse(line)
  rescue StandardError
    nil
  end
  next if command.nil?

  code = command['code'].to_s
  next if code.strip.empty?

  started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

  if code.strip == 'exit'
    respond('type' => 'result', 'output' => drain(CAPTURED_OUT), 'error' => nil,
           'ok' => false, 'result' => nil, 'need_more' => false, 'ms' => elapsed_ms(started),
           'truncated' => false, 'reset' => true)
    break
  end

  if unfinished?(code)
    respond('type' => 'result', 'output' => drain(CAPTURED_OUT), 'error' => nil,
           'ok' => false, 'result' => nil, 'need_more' => true, 'ms' => elapsed_ms(started),
           'truncated' => false)
    next
  end

  payload = { 'type' => 'result', 'need_more' => false }

  begin
    value = Timeout.timeout(EVAL_TIMEOUT) { eval(code, BINDING, '(repl)', 1) }
    payload['ok'] = true
    payload['result'] = value.inspect.byteslice(0, MAX_RESULT)
    payload['error'] = nil
  rescue Timeout::Error
    payload['ok'] = false
    payload['error'] = "Timeout::Error: execution exceeded #{EVAL_TIMEOUT}s"
  rescue StandardError => e
    # SystemExit/SignalException are not StandardError, so user code calling exit or interrupt
    # ends the worker instead of being reported as a value.
    payload['ok'] = false
    payload['error'] = "#{e.class}: #{e.message}"
  end

  captured_error = drain(CAPTURED_ERR)
  payload['output'] = drain(CAPTURED_OUT)
  payload['error'] = [payload['error'], captured_error].compact.reject(&:empty?).join("\n")
  payload['truncated'] = payload['output'].bytesize >= MAX_OUTPUT
  payload['ms'] = elapsed_ms(started)

  respond(payload)
end
