# frozen_string_literal: true

require_relative "helper"
require "puma/cluster"
require "puma/events"
require "puma/log_writer"

class TestConcurrencyIdleShutdown < PumaTest
  FakeWorker = Struct.new(:pid, :index, :phase)

  def test_not_idle_message_is_processed_before_idle_shutdown_decision
    cluster = Puma::Cluster.allocate
    worker = FakeWorker.new(12_345, 0, 0)
    events = Puma::Events.new
    config = Object.new
    config.define_singleton_method(:app_configured?) { true }
    config.define_singleton_method(:run_hooks) { |*| }
    binder = Object.new
    binder.define_singleton_method(:parse) { |*| }
    launcher = Object.new
    launcher.define_singleton_method(:restart_dir) { Dir.pwd }
    launcher.define_singleton_method(:binder) { binder }
    launcher.define_singleton_method(:write_state){}

    cluster.instance_variable_set(:@workers, [worker])
    cluster.instance_variable_set(:@idle_workers, { worker.pid => true })
    cluster.instance_variable_set(:@pending_phased_restart, false)
    cluster.instance_variable_set(:@retired_molds, [])
    cluster.instance_variable_set(:@events, events)
    cluster.instance_variable_set(:@config, config)
    cluster.instance_variable_set(:@launcher, launcher)
    cluster.instance_variable_set(:@log_writer, Puma::LogWriter.strings)
    cluster.instance_variable_set(:@next_check,
      Process.clock_gettime(Process::CLOCK_MONOTONIC))
    cluster.instance_variable_set(:@options, {
      workers: 1,
      preload_app: false,
      binds: [],
      idle_timeout: 1,
      mold_worker: false,
      fork_worker: false,
      tag: nil
    })

    stopped_on_idle = false
    cluster.define_singleton_method(:output_header) { |*| }
    cluster.define_singleton_method(:log) { |*| }
    cluster.define_singleton_method(:warn_ruby_mn_threads){}
    cluster.define_singleton_method(:single_worker_warning){}
    cluster.define_singleton_method(:redirect_io){}
    cluster.define_singleton_method(:start_control){}
    cluster.define_singleton_method(:setup_signals){}
    cluster.define_singleton_method(:stop_workers) { stopped_on_idle = true }
    cluster.define_singleton_method(:spawn_workers) do
      @worker_write << "#{Puma::Const::PipeRequest::PIPE_NOT_IDLE}#{worker.pid}\n"
    end
    cluster.define_singleton_method(:check_workers) do |*|
      @status = :halt
    end

    Puma::Plugins.stub(:fire_background, nil) do
      Signal.stub(:trap, ->(*_args, &_block) { nil }) do
        cluster.run
      end
    end

    refute stopped_on_idle,
      "master must process the pending NOT_IDLE message before shutting down for idle timeout"
    assert_empty cluster.send(:idle_workers)
  end
end
