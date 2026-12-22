# frozen_string_literal: true

require_relative 'helper'

class TimeTest < Minitest::Test
  include BackendHelpers

  MILLISECONDS20 = RbROS2::Duration.new(0, 20_000_000)

  def elapsed
    start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    yield
    Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
  end

  def test_order_and_message
    early = RbROS2::Time.new(1, 5)
    late = RbROS2::Time.new(2, 0)
    assert_operator early, :<, late
    assert_equal [early, late], [late, early].sort
    assert_equal({ sec: 1, nanosec: 5 }, early.to_msg.to_h)
  end

  def test_clock_waits
    clock = RbROS2::Clock.new(:steady_time)
    assert_operator elapsed { assert clock.sleep_for(MILLISECONDS20) }, :>=, 0.019
    assert_operator elapsed { assert clock.sleep_until(clock.now + MILLISECONDS20) }, :>=, 0.019
    assert clock.sleep_until(clock.now - MILLISECONDS20)
    assert_raises(RbROS2::Error) { clock.sleep_until(RbROS2::Clock.new(:system_time).now) }
  end

  def test_rate
    rate = RbROS2::WallRate.new(50)
    assert_equal [20_000_000, :steady_time], [rate.period.nanoseconds, rate.type]
    assert_operator elapsed { 3.times { assert rate.sleep } }, :>=, 0.055
    sleep 0.05
    refute rate.sleep
    rate.reset
    assert rate.sleep
    assert_equal :system_time, RbROS2::Rate.new(MILLISECONDS20).type
  end
end
