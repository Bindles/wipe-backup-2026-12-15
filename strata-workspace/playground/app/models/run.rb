require 'tmpdir'
require 'fileutils'

class Run < ApplicationRecord
  belongs_to :user, optional: true

  validates :language, presence: true, inclusion: { in: %w[ruby cpp] }
  validates :code, presence: true

  MAX_OUTPUT = ENV.fetch('PG_MAX_OUTPUT_BYTES', 20_000).to_i
  EVAL_TIMEOUT = ENV.fetch('PG_REPL_EVAL_TIMEOUT', 10).to_i
  COMPILE_TIMEOUT = ENV.fetch('PG_COMPILE_TIMEOUT', 30).to_i
  MAX_FLAGS = 200

  # Compiler/runtimes the runner is allowed to use (see .env.example).
  CPP_COMPILER = ENV.fetch('CPP_COMPILER', 'g++').freeze
  RUBY_BIN = ENV.fetch('RUBY_BIN', 'ruby').freeze

  # Only plain switch-style flags; -o/-Wl/-L/-l and shell metacharacters are rejected so the
  # compiler always writes into our own tmpdir.
  SAFE_FLAG = /\A-[A-Za-z0-9_=+.,\-]{1,40}\z/
  BLOCKED_FLAGS = /\A-(?:o|Wl|L|l|r|fopen-sce|static)\z/

  attr_accessor :flags, :mode, :compile_errors

  # Compile (C++) or evaluate (Ruby), then persist. Returns self so the controller can answer
  # with exactly the keys the single-page app reads.
  def execute!
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    if language == 'cpp'
      compile_and_run
    else
      out, err, status, = capture([RUBY_BIN, '-e', code], EVAL_TIMEOUT)
      self.stdout, self.stderr, self.exit_code, self.compile_errors = out, err, status, nil
    end

    self.duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
    save!
    self
  end

  def truncated?
    stdout.to_s.bytesize >= MAX_OUTPUT || stderr.to_s.bytesize >= MAX_OUTPUT ||
      compile_errors.to_s.bytesize >= MAX_OUTPUT
  end

  def payload
    {
      id: id,
      language: language,
      code: code,
      stdout: stdout.to_s,
      stderr: stderr.to_s,
      compile_errors: compile_errors,
      exit: exit_code,
      ms: duration_ms,
      truncated: truncated?,
      created_at: created_at
    }
  end

  private

  def compile_and_run
    tmpdir = Dir.mktmpdir('playground-cpp-')
    src = File.join(tmpdir, 'main.cpp')
    exe = File.join(tmpdir, windows? ? 'a.exe' : 'a.out')
    File.write(src, code)

    diagnostics, _, status, timed_out =
      capture(sandbox([CPP_COMPILER, '-std=c++20', '-O0', *safe_flags, '-o', exe, src]), COMPILE_TIMEOUT, merge_stderr: true)

    if status != 0 || timed_out
      self.compile_errors, self.stdout, self.stderr, self.exit_code = diagnostics, '', '', status
      return
    end

    # mode=compile only reports diagnostics; the client uses it to lint without running.
    return if mode.to_s == 'compile'

    out, err, run_status, = capture(sandbox([exe]), EVAL_TIMEOUT)
    self.stdout, self.stderr, self.exit_code, self.compile_errors = out, err, run_status, nil
  ensure
    FileUtils.rm_rf(tmpdir) if tmpdir
  end

  # Runs `cmd` (array, never a shell string) and returns [stdout, stderr, exit_status, timed_out].
  # Reader threads let us enforce a wall-clock deadline without relying on IO#wait_readable,
  # which Ruby does not support on Windows.
  def capture(cmd, timeout, merge_stderr: false)
    out_r, out_w = IO.pipe
    err_r, err_w = merge_stderr ? [out_r, out_w] : IO.pipe

    begin
      pid = Process.spawn(cmd, in: File::NULL, out: out_w, err: err_w, pgroup: true)
    rescue Errno::ENOENT, Errno::EACCES => e
      [out_r, out_w, err_r, err_w].each { |io| io.close rescue nil }
      return ['', "#{cmd.first} not available: #{e.message}", 127, false]
    end

    out_w.close
    err_w.close unless merge_stderr

    out = +''
    err = +''
    t_out = read_thread(out_r, out)
    t_err = merge_stderr ? nil : read_thread(err_r, err)

    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
    [t_out, t_err].compact.each do |t|
      remaining = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
      t.join(remaining > 0 ? remaining : 0.01)
    end

    if [t_out, t_err].compact.any?(&:alive?)
      terminate(pid)
      out << "\n[timeout: killed after #{timeout}s]"
      status = 124
    else
      status = exit_status(pid)
    end

    [clip(out), clip(err), status, status == 124]
  ensure
    [out_r, out_w, err_r, err_w].each { |io| io.close rescue nil }
  end

  def read_thread(io, buffer)
    Thread.new do
      begin
        while buffer.bytesize < MAX_OUTPUT
          buffer << io.readpartial(4096)
        end
      rescue EOFError, IOError, Errno::EBADF
        nil
      end
    end
  end

  def exit_status(pid)
    Process.waitpid2(pid).last.exitstatus || 0
  rescue Errno::ECHILD, Errno::ESRCH
    0
  end

  def terminate(pid)
    Process.detach(pid)
    Process.kill('TERM', -pid)
  rescue StandardError
    Process.kill('TERM', pid) rescue nil
  end

  def safe_flags
    flags.to_s.split.select { |f| f.match?(SAFE_FLAG) && !f.match?(BLOCKED_FLAGS) }.first(12)
  end

  def sandbox(cmd)
    return cmd if windows?
    runner = Rails.root.join('bin', 'sandbox-run')
    runner.exist? ? [runner.to_s, *cmd] : cmd
  end

  def windows?
    RUBY_PLATFORM.match?(/mswin|mingw|windows/i)
  end

  def clip(text)
    text.to_s.byteslice(0, MAX_OUTPUT)
  end
end
