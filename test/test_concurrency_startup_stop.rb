# frozen_string_literal: true

require_relative "helper"
require "puma/single"
require "puma/log_writer"

class TestConcurrencyStartupStop < PumaTest
  def test_stop_during_boot_prevents_server_from_starting
    single = Puma::Single.allocate
    started = false

    fake_server = Object.new
    fake_server.define_singleton_method(:run) do
      started = true
      thread = Object.new
      thread.define_singleton_method(:join) { true }
      thread
    end
    fake_server.define_singleton_method(:stop) { |*| }

    single.instance_variable_set(:@server, nil)
    single.instance_variable_set(:@events, Object.new.tap do |events|
      events.define_singleton_method(:fire_after_booted!){}
    end)
    single.instance_variable_set(:@launcher, Object.new.tap do |launcher|
      launcher.define_singleton_method(:write_state){}
    end)
    single.instance_variable_set(:@log_writer, Puma::LogWriter.strings)

    single.define_singleton_method(:output_header) { |*| }
    single.define_singleton_method(:load_and_bind) { single.stop }
    single.define_singleton_method(:start_control){}
    single.define_singleton_method(:start_server) { fake_server }
    single.define_singleton_method(:log) { |*| }
    single.define_singleton_method(:warn_ruby_mn_threads){}
    single.define_singleton_method(:redirect_io){}

    Puma::Plugins.stub(:fire_background, nil) do
      single.run
    end

    refute started, "stop requested during boot must prevent the server from starting"
  end
end
