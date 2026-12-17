# frozen_string_literal: true

require_relative "helper"
require "timeout"
require "puma/runner"
require "puma/cluster/worker"

class TestConcurrencyWorkerRestart < PumaTest
  def test_sigterm_is_not_lost_when_fork_thread_clears_restart_queue
    skip_unless :fork

    worker_r, worker_w = IO.pipe
    fork_r, fork_w = IO.pipe
    check_r, check_w = IO.pipe
    join_r, join_w = IO.pipe

    pid = fork do
      worker_r.close
      fork_w.close
      check_w.close
      join_w.close

      log_writer = Puma::LogWriter.strings
      config = Object.new
      config.define_singleton_method(:run_hooks) { |*| }

      server = Object.new
      server.define_singleton_method(:run) do
        worker_w << "R\n"
        thread = Object.new
        thread.define_singleton_method(:join) { join_r.read(1) }
        thread
      end
      server.define_singleton_method(:stop) { |*| }
      server.define_singleton_method(:begin_restart) { |*| }

      worker = Puma::Cluster::Worker.allocate
      worker.instance_variable_set(:@index, 0)
      worker.instance_variable_set(:@master, Process.ppid)
      worker.instance_variable_set(:@check_pipe, check_r)
      worker.instance_variable_set(:@worker_write, worker_w)
      worker.instance_variable_set(:@fork_pipe, fork_r)
      worker.instance_variable_set(:@wakeup, nil)
      worker.instance_variable_set(:@app, nil)
      worker.instance_variable_set(:@hook_data, {})
      worker.instance_variable_set(:@worker_pids, [])
      worker.instance_variable_set(:@options, {
        fork_worker: true,
        mold_worker: false,
        tag: nil,
        worker_check_interval: 1
      })
      worker.instance_variable_set(:@config, config)
      worker.instance_variable_set(:@log_writer, log_writer)

      worker.define_singleton_method(:start_server) { server }
      worker.define_singleton_method(:start_stat_thread) { nil }

      worker.run
      exit! 0
    end

    worker_w.close
    fork_r.close
    check_r.close
    join_r.close

    assert_equal "b", read_message(worker_r)[0, 1]

    fork_w.write("0\n")
    assert_equal "R", read_message(worker_r)

    Process.kill("TERM", pid)
    assert_equal "e", read_message(worker_r)[0, 1]
    sleep 0.05

    fork_w.write("-1\n")
    sleep 0.1
    begin
      join_w.write("x")
    rescue Errno::EPIPE
    end

    exited = wait_for_exit(pid, 2)
    unless exited
      Process.kill(:KILL, pid) rescue nil
      Process.wait(pid) rescue nil
    end

    assert exited, "worker did not exit after SIGTERM; restart queue lost the stop"
  ensure
    [worker_r, worker_w, fork_r, fork_w, check_r, check_w, join_r, join_w].each do |io|
      io&.close unless io&.closed?
    end
    Process.kill(:KILL, pid) rescue nil
    Process.wait(pid) rescue nil
  end

  private

  def read_message(io)
    message = Timeout.timeout(2) { io.gets }
    flunk "timed out waiting for worker message" if message.nil?
    message.chomp
  end

  def wait_for_exit(pid, timeout)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
    loop do
      _, status = Process.waitpid2(pid, Process::WNOHANG)
      return true if status
      return false if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline
      sleep 0.01
    end
  rescue Errno::ECHILD
    true
  end
end
