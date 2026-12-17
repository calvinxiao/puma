# frozen_string_literal: true

require_relative "helper"
require "puma/cluster"

class TestConcurrencyMoldForkPipe < PumaTest
  class FakeMold
    attr_reader :pid, :retired

    def initialize(pid)
      @pid = pid
      @retired = false
    end

    def retire!
      @retired = true
    end
  end

  def test_new_mold_waits_for_old_mold_to_stop_reading
    old_mold = FakeMold.new(1001)
    new_mold = FakeMold.new(1002)
    cluster = Puma::Cluster.allocate
    cluster.instance_variable_set(:@promoted_mold, new_mold)
    cluster.instance_variable_set(:@mold, old_mold)
    cluster.instance_variable_set(:@retired_molds, [])
    cluster.instance_variable_set(:@pending_mold, nil)
    cluster.instance_variable_set(:@retiring_mold, nil)
    cluster.instance_variable_set(:@mold_ready, false)
    cluster.instance_variable_set(:@log_writer, Puma::LogWriter.strings)

    cluster.send(:activate_mold, new_mold)

    assert old_mold.retired
    assert_same new_mold, cluster.instance_variable_get(:@promoted_mold)
    refute_same new_mold, cluster.instance_variable_get(:@mold)

    cluster.send(:mold_retired, old_mold)

    assert_nil cluster.instance_variable_get(:@promoted_mold)
    assert_same new_mold, cluster.instance_variable_get(:@mold)
    assert cluster.instance_variable_get(:@mold_ready)
  end
end
