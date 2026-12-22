# frozen_string_literal: true

ENV['RBROS2_BACKEND'] ||= 'emulator'

require 'minitest/autorun'
require 'tempfile'
require 'rbros2_mujoco_bridge'

# Helpers for the tests of the bridge.
module BridgeHelpers
  CARTPOLE = File.expand_path('../../examples/cartpole.xml', __dir__)

  def setup
    RbROS2.init unless RbROS2.ok?
    @executor = RbROS2::Executors::SingleThreadedExecutor.new
    @node = RbROS2::Node.new(unique('test'))
    @executor.add_node(@node)
  end

  def unique(name) = "#{name}_#{Process.pid}_#{object_id}"

  def wait_until(seconds = 5)
    finish = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    until yield
      flunk 'nothing happened in time' if Process.clock_gettime(Process::CLOCK_MONOTONIC) > finish

      @executor.spin_once(RbROS2::Duration.new(0, 10_000_000))
    end
  end

  def numbers(bytes, width) = bytes.unpack('E*').each_slice(width).to_a
end
