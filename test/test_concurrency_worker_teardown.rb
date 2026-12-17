# frozen_string_literal: true

require_relative "helper"
require "puma/cluster"
require "rbconfig"

class TestConcurrencyWorkerTeardown < PumaTest
  class FakeWorker
    attr_reader :pid, :index
    attr_accessor :process_status

    def initialize(pid, index = 0)
      @pid = pid
      @index = index
      @term = false
    end

    def term?
      @term
    end

    def term
      @term = true
    end
  end

  def test_sigterm_teardown_reuses_reaped_worker_status
    child = Process.spawn(RbConfig.ruby, "-e", "")
    _, status = Process.wait2(child)

    worker = FakeWorker.new(12_345)
    hooks = []
    config = Object.new
    config.define_singleton_method(:run_hooks) { |name, w, *| hooks << [name, w] }

    cluster = Puma::Cluster.allocate
    cluster.instance_variable_set(:@workers, [worker])
    cluster.instance_variable_set(:@options, {})
    cluster.instance_variable_set(:@config, config)
    cluster.instance_variable_set(:@log_writer, Puma::LogWriter.strings)
    cluster.instance_variable_set(:@promoted_mold, nil)
    cluster.instance_variable_set(:@mold, nil)
    cluster.instance_variable_set(:@retired_molds, [])

    original_reap = cluster.method(:reap)
    reentered = false
    cluster.define_singleton_method(:reap) do |handle, reaped_children|
      unless reentered
        reentered = true
        cluster.send(:wait_workers)
        throw :trap_exit
      end
      original_reap.call(handle, reaped_children)
    end

    wait2_calls = 0
    wait2 = lambda do |*args, **kwargs|
      if args.first == -1
        wait2_calls += 1
        wait2_calls == 1 ? [worker.pid, status] : nil
      else
        raise Errno::ECHILD
      end
    end

    Process.stub(:wait2, wait2) do
      catch(:trap_exit) { cluster.send(:wait_workers) }
    end

    assert_equal [[:after_worker_shutdown, worker]], hooks,
      "reentrant teardown must run the shutdown hook for this worker"
  end
end
