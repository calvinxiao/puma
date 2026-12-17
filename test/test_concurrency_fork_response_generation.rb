# frozen_string_literal: true

require_relative "helper"
require "puma/cluster"

class TestConcurrencyForkResponseGeneration < PumaTest
  def setup
    @cluster = Puma::Cluster.allocate
    @handle = Puma::Cluster::WorkerHandle.new(1, nil, 0, {})
    @handle.fork_token = 2
    @cluster.instance_variable_set(:@workers, [@handle])
  end

  def test_stale_fork_response_does_not_bind_reused_index
    killed = []
    killer = ->(signal, pid) { killed << [signal, pid] }

    bound = Process.stub(:kill, killer) do
      @cluster.send(:bind_forked_worker, 4242, 1, 1)
    end

    assert_nil bound
    assert_nil @handle.pid
    assert_equal [["KILL", 4242]], killed
  end

  def test_current_fork_response_binds_reused_index
    bound = @cluster.send(:bind_forked_worker, 4243, 1, 2)

    assert_same @handle, bound
    assert_equal 4243, @handle.pid
  end
end
