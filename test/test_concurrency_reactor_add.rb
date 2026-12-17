# frozen_string_literal: true

require_relative "helper"
require "puma/reactor"

class TestConcurrencyReactorAdd < PumaTest
  def test_add_does_not_report_rejection_after_enqueuing_client
    reactor = Puma::Reactor.allocate
    input = Queue.new
    selector = Object.new
    selector.define_singleton_method(:wakeup) { raise IOError, "selector is closed" }

    reactor.instance_variable_set(:@input, input)
    reactor.instance_variable_set(:@selector, selector)

    result = reactor.add(Object.new)

    assert result || input.empty?,
      "Reactor#add returned false after the client was already enqueued"
  end
end
