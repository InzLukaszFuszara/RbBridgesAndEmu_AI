# frozen_string_literal: true

require_relative 'helper'
require 'open3'
require 'rbconfig'
require 'tmpdir'

# Features of the emulator itself.
class EmulatorTest < Minitest::Test
  LIBRARY = File.expand_path('../lib', __dir__)

  def run_ruby(code, environment = {}, *options)
    environment = { 'RBROS2_BACKEND' => nil }.merge(environment)
    output, status = Open3.capture2e(environment, RbConfig.ruby, '-I', LIBRARY, *options, '-e', code)
    assert_predicate status, :success?, output
    output
  end

  def test_program_for_rbros2_works_without_changes
    code = "require 'rbros2'; RbROS2.init; puts RbROS2::Node.new('talker').fully_qualified_name"
    assert_equal "/talker\n", run_ruby(code, {}, '-r', 'rbros2_emulator/drop_in')
  end

  def test_variable_chooses_the_emulator
    code = "require 'rbbridge'; puts RbBridge.load_backend"
    assert_equal "emulator\n", run_ruby(code, { 'RBROS2_BACKEND' => 'emulator' })
  end

  def test_missing_ros_is_not_replaced_silently
    code = "require 'rbbridge'; begin; RbBridge.load_backend; rescue LoadError => e; puts e.message; end"
    output, = Open3.capture2e({ 'RBROS2_BACKEND' => nil, 'RUBYLIB' => nil }, RbConfig.ruby, '-I', LIBRARY, '-e', code)
    skip 'rbros2 is installed' if output == ''
    assert_match(/RBROS2_BACKEND=emulator/, output)
  end

  def test_unknown_backend
    assert_equal "ArgumentError\n",
                 run_ruby("require 'rbbridge'; begin; RbBridge.load_backend('x'); rescue => e; puts e.class; end")
  end

  def test_own_interface
    RbROS2Emulator::Interfaces.define('my_msgs/msg/Reward', <<~MSG)
      # Comment
      uint8 GOOD=1
      float64 value 1.5   # default
      string<=5 name "x"
      Reward2[<=2] parts
    MSG
    RbROS2Emulator::Interfaces.define('my_msgs/msg/Reward2', 'int8[2] pair [1, -1]')
    message = RbROS2Emulator::Message.load('my_msgs/msg/Reward').new(parts: [{}])
    assert_equal({ value: 1.5, name: 'x', parts: [{ pair: [1, -1] }] }, message.to_h)
    assert_equal message, message.class.deserialize(message.serialize)
  end

  def test_own_interface_from_a_directory
    Dir.mktmpdir do |directory|
      FileUtils.mkdir_p("#{directory}/lab_msgs/srv")
      File.write("#{directory}/lab_msgs/srv/Add.srv", "int64 a\nint64 b\n---\nint64 sum\n")
      code = "require 'rbros2_emulator'; p RbROS2Emulator::ServiceDefinition.load('lab_msgs/srv/Add')::Response.new.to_h[:sum]"
      assert_equal "0\n", run_ruby(code, { 'RBROS2_EMULATOR_INTERFACES' => directory })
    end
  end

  def test_unsupported_parts_say_what_to_do
    [-> { RbROS2Emulator::Action }, -> { RbROS2Emulator::QoS.new(1).avoid_ros_namespace_conventions }].each do |use|
      assert_match(/RBROS2_BACKEND=ros2/, assert_raises(RbROS2Emulator::UnsupportedError, &use).message)
    end
    assert_raises(NameError) { RbROS2Emulator::Unknown }
  end

  def test_arguments
    arguments = %w[program --ros-args -r a:=b -- 5]
    assert_equal %w[program 5], RbROS2Emulator.remove_ros_arguments(arguments)
  end

  def test_shutdown
    code = <<~RUBY
      require 'rbros2_emulator/drop_in'
      RbROS2.init
      node = RbROS2::Node.new('a')
      publisher = node.create_publisher('std_msgs/msg/Empty', 'a', 1)
      RbROS2.on_shutdown { puts 'end' }
      timer = node.create_wall_timer(RbROS2::Duration.new(0, 1_000_000)) { RbROS2.shutdown }
      RbROS2.spin(node)
      begin
        publisher.publish(publisher.message_type.new)
      rescue RbROS2::Exceptions::RCLError
        RbROS2.init
        puts RbROS2.ok?, RbROS2::Node.new('b').node_names.inspect
      end
    RUBY
    assert_equal "end\ntrue\n[\"/b\"]\n", run_ruby(code)
  end

  def test_logger
    code = <<~RUBY
      require 'rbros2_emulator'
      log = RbROS2Emulator.get_logger('a').get_child('b')
      3.times { log.info_once('once') }
      3.times { |i| log.warn_skipfirst(i) }
      log.debug('hidden')
      RbROS2Emulator.get_logger('a').level = :debug
      log.debug('visible')
    RUBY
    lines = run_ruby(code).lines.map { |line| line.sub(/\[\d+\.\d+\] /, '').chomp }
    assert_equal ['[INFO] [a.b]: once', '[WARN] [a.b]: 1', '[WARN] [a.b]: 2', '[DEBUG] [a.b]: visible'], lines
  end

  def test_throttled_logs
    code = <<~RUBY
      logger = RbROS2.get_logger('log')
      clock = RbROS2::Clock.new(:steady_time)
      5.times { logger.info_throttle(clock, 60_000, 'one') }
      3.times { logger.info_skipfirst('two') }
      logger.info_function(-> { false }, 'never')
      logger.info_expression(true, 'last')
    RUBY
    output = run_ruby(code, {}, '-r', 'rbros2_emulator/drop_in')
    assert_equal(%w[one two two last], output.lines.map { |line| line.split.last })
  end

  def test_emulator_after_the_real_library
    code = "$LOADED_FEATURES << '/gems/rbros2.rb'; module RbROS2; end; require 'rbros2_emulator/drop_in'"
    output, = Open3.capture2e(RbConfig.ruby, '-I', LIBRARY, '-e', code)
    assert_match(/rbros2 is already loaded/, output)
  end
end
