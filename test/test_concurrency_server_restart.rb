# frozen_string_literal: true

require_relative "helper"
require "puma/server"

class TestConcurrencyServerRestart < PumaTest
  def test_restart_restores_queue_requests
    server = Puma::Server.new(
      ->(_env) { [204, {}, []] },
      nil,
      log_writer: Puma::LogWriter.strings,
      min_threads: 1,
      max_threads: 1,
      queue_requests: true
    )
    server.add_tcp_listener "127.0.0.1", 0

    server.run
    server.stop(true)
    server.run

    assert server.instance_variable_get(:@queue_requests),
      "Server#run must restore queue_requests on restart"
  ensure
    server&.stop(true)
  end
end
