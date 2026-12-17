# frozen_string_literal: true

require_relative "helper"
require "puma/server"

class TestConcurrencyStatsPeak < PumaTest
  class RacingReactor
    attr_reader :lost_peak

    def initialize
      @max = 1
      @lost_peak = false
    end

    def reactor_max
      sampled = @max
      @max = 2 if sampled == 1
      sampled
    end

    def reactor_max=(value)
      @lost_peak = true if value.zero? && @max == 2
      @max = value
    end

    def take_reactor_max
      value = @max
      @max = 0
      value
    end
  end

  class FakePool
    def stats; {}; end
    def reset_max; end
  end

  def test_stats_does_not_clear_reactor_peak_recorded_after_read
    server = Puma::Server.new(
      ->(_env) { [204, {}, []] },
      nil,
      log_writer: Puma::LogWriter.strings,
      queue_requests: false
    )
    reactor = RacingReactor.new
    server.instance_variable_set(:@reactor, reactor)
    server.instance_variable_set(:@thread_pool, FakePool.new)

    server.stats

    refute reactor.lost_peak,
      "Server#stats must not reset a reactor peak that was recorded after its snapshot"
  end
end
