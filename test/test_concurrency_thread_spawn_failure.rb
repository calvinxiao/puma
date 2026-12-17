# frozen_string_literal: true

require_relative "helper"
require "puma/thread_pool"

class TestConcurrencyThreadSpawnFailure < PumaTest
  def test_thread_new_failure_rolls_back_spawned_count
    pool = Puma::ThreadPool.new(
      "test",
      { min_threads: 0, max_threads: 1 }
    ) { |_processor, _work| }

    failing_new = ->(*args, **kwargs, &_block) { raise ThreadError, "can't create Thread" }
    Thread.stub(:new, failing_new) do
      assert_raises(ThreadError) { pool << :work }
    end

    assert_equal 0, pool.spawned,
      "failed Thread.new must not leave an inflated spawned count"
    assert_equal 1, pool.backlog,
      "queued work must remain available for a later worker"
  ensure
    pool&.shutdown(0)
  end
end
