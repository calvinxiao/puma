# frozen_string_literal: true

require_relative "helper"
require "puma/runner"
require "puma/cluster/worker"

class TestConcurrencyWorkerSigchld < PumaTest
  def test_sigchld_before_pid_is_recorded_does_not_leak_child
    skip_unless :fork

    read_result, write_result = IO.pipe
    pid = fork do
      read_result.close

      worker = Puma::Cluster::Worker.allocate
      worker.instance_variable_set(:@worker_pids, [])
      worker.instance_variable_set(:@wakeup, nil)
      worker.send(:trap_sigchld)

      exit_read, exit_write = IO.pipe
      child_pid = fork do
        exit_read.close
        exit! 0
      end
      exit_write.close
      exit_read.read

      sleep 0.1

      worker.instance_variable_get(:@worker_pids) << child_pid
      sleep 0.1

      leaked = begin
        Process.waitpid(child_pid, Process::WNOHANG) == child_pid
      rescue Errno::ECHILD
        false
      end

      write_result.write(leaked ? "leaked" : "reaped")
      write_result.close
      exit! 0
    end
    write_result.close

    result = read_result.read
    Process.wait(pid)

    assert_equal "reaped", result,
      "SIGCHLD consumed before the pid is recorded leaves the child unreaped"
  ensure
    read_result&.close
    write_result&.close
    Process.kill(:KILL, pid) rescue nil
    Process.wait(pid) rescue nil
  end
end
