# frozen_string_literal: true

require_relative 'helper'

# Compares the emulator with rbros2 loaded into the same process.
class ParityTest < Minitest::Test
  EMULATED = RbROS2Emulator::Message
  TYPES = Dir[File.join(RbROS2Emulator::Interfaces::BUNDLED, '*/msg/*.msg')].map do |path|
    path.delete_suffix('.msg').split('/').last(3).join('/')
  end

  def setup
    skip 'needs RBROS2_BACKEND=ros2' unless RbBridge.backend == 'ros2'
  end

  def test_fields_and_defaults_of_every_message
    TYPES.each do |type|
      real = RbROS2::Message.load(type)
      emulated = EMULATED.load(type)
      assert_equal real.fields.map(&:to_a), emulated.fields.map(&:to_a), type
      assert_equal real.new.to_h, emulated.new.to_h, type
    end
  end

  def test_bytes_of_every_message
    random = Random.new(1)
    (TYPES - ['example_interfaces/msg/WString']).each do |type|
      values = random_values(EMULATED.load(type), random)
      real = RbROS2::Message.load(type)
      emulated = EMULATED.load(type)
      bytes = emulated.new(**values).serialize
      # ROS 2 leaves random bytes between the values and unused ones at the end.
      assert_equal bytes, emulated.deserialize(real.new(**values).serialize).serialize, type
      assert_equal emulated.deserialize(bytes).to_h, real.deserialize(bytes).to_h, type
    end
  end

  # Every class, module and method of rbros2 is emulated or named in RbROS2Emulator::Unsupported.
  def test_api
    missing = RbROS2.constants.reject do |name|
      RbROS2Emulator.const_defined?(name) || RbROS2Emulator::Unsupported::CONSTANTS.include?(name)
    end
    assert_empty missing - %i[RclInterfaces VERSION]
    RbROS2.constants.grep(/\A[A-Z][a-z]/).each { |name| compare_methods(name) if RbROS2Emulator.const_defined?(name) }
    assert_empty RbROS2.singleton_methods - RbROS2Emulator.singleton_methods
  end

  # Methods that only the emulator has would stop working on ROS 2.
  def test_no_additional_methods
    internal = %i[link copy write complete ready? accepts? limit nanoseconds simulated=]
    [RbROS2::Node, RbROS2::Clock, RbROS2::Client, RbROS2::Service, RbROS2::Future, RbROS2::QoS, RbROS2::Publisher,
     RbROS2::Subscription, RbROS2::Parameter, RbROS2::Message, RbROS2::Executor].each do |real|
      emulated = RbROS2Emulator.const_get(real.name.split('::').last)
      assert_empty emulated.public_instance_methods - real.public_instance_methods - internal, real
    end
  end

  private

  def compare_methods(name)
    real, emulated = [RbROS2, RbROS2Emulator].map { |library| library.const_get(name) }
    return unless real.is_a?(Class) && real != RbROS2::Error

    assert_empty real.public_instance_methods - emulated.public_instance_methods - %i[attach], name
  end

  def random_values(type, random)
    type.fields.to_h do |field|
      count = field.array_size.positive? && !field.upper_bound ? field.array_size : random.rand(3)
      count = [count, field.array_size].min if field.upper_bound
      values = Array.new(count) { random_value(field, random) }
      [field.name, field.array ? values : random_value(field, random)]
    end
  end

  def random_value(field, random)
    case field.type
    when :message then random_values(EMULATED.load(field.message_type), random)
    when :string then 'aż' * random.rand(4)
    when :boolean then random.rand(2) == 1
    when :float, :double then random.rand(-9..9) / 2.0
    else random.rand(100)
    end
  end
end
