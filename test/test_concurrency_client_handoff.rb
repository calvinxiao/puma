# frozen_string_literal: true

require_relative "helper"
require "puma/server"
require "puma/io_buffer"

class TestConcurrencyClientHandoff < PumaTest
  class FakeClient
    attr_reader :io_buffer, :reactor_error

    def initialize
      @io_buffer = Puma::IOBuffer.new
      @reactor_error = nil
    end

    def finish(*); end
    def reset; end
    def has_back_to_back_requests?; true; end
    def process_back_to_back_requests; true; end
    def close; end
  end

  class FakePool
    def initialize(client)
      @client = client
    end

    def waiting; 0; end
    def with_force_shutdown; yield; end
    def with_mutex; yield; end

    def <<(client)
      client.io_buffer.write("new-owner-response")
      self
    end
  end

  def test_client_handoff_does_not_reset_new_owners_io_buffer
    server = Puma::Server.new(
      ->(_env) { [204, {}, []] },
      nil,
      log_writer: Puma::LogWriter.strings,
      queue_requests: false
    )
    server.instance_variable_set(:@status, :run)
    client = FakeClient.new
    pool = FakePool.new(client)
    server.instance_variable_set(:@thread_pool, pool)
    server.define_singleton_method(:handle_request) { |*| :keep_alive }

    server.send(:process_client, nil, client)

    assert_equal "new-owner-response", client.io_buffer.string,
      "old worker must not reset io_buffer after handing the client to the pool"
  end
end
