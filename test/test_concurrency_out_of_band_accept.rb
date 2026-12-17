# frozen_string_literal: true

require_relative "helper"
require "socket"
require "timeout"
require "puma/server"

class TestConcurrencyOutOfBandAccept < PumaTest
  def test_accept_does_not_run_while_out_of_band_hook_is_active
    first_in_app = Queue.new
    release_first = Queue.new
    oob_entered = Queue.new
    oob_gate = Queue.new
    oob_release = Queue.new
    checked = Queue.new
    accepted = Queue.new

    app = lambda do |env|
      if env["PATH_INFO"] == "/first"
        first_in_app << true
        release_first.pop
      end
      [200, {}, ["ok"]]
    end
    oob = [{
      block: lambda do
        oob_entered << true
        oob_gate << true
        oob_release.pop
      end
    }]

    server = Puma::Server.new(
      app,
      nil,
      log_writer: Puma::LogWriter.strings,
      min_threads: 1,
      max_threads: 1,
      out_of_band: oob
    )
    port = server.add_tcp_listener("127.0.0.1", 0).addr[1]
    server.run
    pool = server.instance_variable_get(:@thread_pool)

    first = TCPSocket.new("127.0.0.1", port)
    first.write("GET /first HTTP/1.1\r\nHost: test\r\n\r\n")
    first_in_app.pop

    original_wait = pool.method(:wait_while_out_of_band_running)
    first_check = true
    pool.define_singleton_method(:wait_while_out_of_band_running) do
      original_wait.call
      if first_check
        first_check = false
        checked << true
        oob_gate.pop
      end
    end

    listener = server.binder.ios.last
    listener.define_singleton_method(:accept_nonblock) do |*|
      accepted << true
      raise IO::WaitReadable
    end

    second = TCPSocket.new("127.0.0.1", port)
    Timeout.timeout(2) { checked.pop }

    release_first << true
    Timeout.timeout(2) { oob_entered.pop }

    accepted_while_oob = begin
      Timeout.timeout(1) { accepted.pop }
    rescue Timeout::Error
      nil
    end

    assert_nil accepted_while_oob,
      "accept must not run while the out-of-band hook is active"
  ensure
    oob_release << true if oob_release
    release_first << true if release_first
    first&.close rescue nil
    second&.close rescue nil
    server&.stop(true) rescue nil
  end
end
