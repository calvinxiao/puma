# frozen_string_literal: true

require_relative "helper"
require "puma/cluster"
require "puma/events"
require "puma/log_writer"

class TestConcurrencyPhasedRestart < PumaTest
  FakeWorker = Struct.new(:pid, :index, :phase)

  def test_refork_accepted_during_start_is_not_lost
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

    cluster.instance_variable_set(:@phase, 0)
    cluster.instance_variable_set(:@workers, [worker])
    cluster.instance_variable_set(:@pending_phased_restart, :refork)
    cluster.instance_variable_set(:@next_check,
      Process.clock_gettime(Process::CLOCK_MONOTONIC))
    cluster.instance_variable_set(:@retired_molds, [])
    cluster.instance_variable_set(:@events, events)
    cluster.instance_variable_set(:@config, config)
    cluster.instance_variable_set(:@launcher, launcher)
    cluster.instance_variable_set(:@log_writer, Puma::LogWriter.strings)
    cluster.instance_variable_set(:@options, {
      workers: 2,
      preload_app: false,
      binds: [],
      idle_timeout: nil,
      mold_worker: false,
      fork_worker: true,
      tag: nil
    })

    cluster.define_singleton_method(:output_header) { |*| }
    cluster.define_singleton_method(:log) { |*| }
    cluster.define_singleton_method(:warn_ruby_mn_threads){}
    cluster.define_singleton_method(:single_worker_warning){}
    cluster.define_singleton_method(:redirect_io){}
    cluster.define_singleton_method(:start_control){}
    cluster.define_singleton_method(:spawn_workers){}
    cluster.define_singleton_method(:check_workers) { |*| }
    cluster.define_singleton_method(:stop_workers){}
    cluster.define_singleton_method(:setup_signals){}

    phase_incremented = Queue.new
    release_directory_change = Queue.new
    dir_stub = lambda do |_dir|
      phase_incremented << true
      release_directory_change.pop
      true
    end
    second_request = Thread.new do
      phase_incremented.pop
      cluster.fork_worker!
      cluster.instance_variable_set(:@status, :stop)
      release_directory_change << true
    end

    Puma::Plugins.stub(:fire_background, nil) do
      Dir.stub(:chdir, dir_stub) do
        Signal.stub(:trap, ->(*_args, &_block) { nil }) do
          cluster.run
        end
      end
    end
    second_request.join

    pending = cluster.instance_variable_get(:@pending_phased_restart)
    phase = cluster.instance_variable_get(:@phase)
    assert(pending == :refork || worker.phase <= phase,
      "worker 0 is ahead of the current phase with no pending refork")
  end
end
